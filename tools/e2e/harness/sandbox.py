"""One case's world: its own XDG folders, a headless Wayland compositor
(weston, no X server anywhere) and the app, started, killed and started again
on the same folders. Logs go to the case's folder in E2E_RUN_DIR."""

import os
import shutil
import signal
import subprocess
import tempfile
import time
from pathlib import Path

from harness.hook import Hook
from harness.log import Failure, scaled, wait_until


class Compositor:
    """weston --backend=headless on a socket of its own, in the case's
    XDG_RUNTIME_DIR. Every run is software-rendered and needs no GPU."""

    def __init__(self, runtime, out):
        self.socket = "wayland-e2e"
        self.log = open(out / "weston.log", "wb")
        self.proc = subprocess.Popen(
            ["weston", "--backend=headless", f"--socket={self.socket}", "--width=1280", "--height=800", "--no-config"],
            env={**os.environ, "XDG_RUNTIME_DIR": str(runtime), "WAYLAND_DISPLAY": ""},
            stdout=self.log,
            stderr=subprocess.STDOUT,
        )
        try:
            wait_until("the compositor's socket", lambda: (runtime / self.socket).exists(), 20)
        except BaseException:
            self.stop()
            raise

    def stop(self):
        self.proc.terminate()
        try:
            self.proc.wait(5)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
        self.log.close()


class Bus:
    """A private session bus: the app talks to D-Bus (notifications, Postal) and
    aborts without one. Nothing else is on it, so every call fails softly."""

    def __init__(self, runtime):
        self.address = f"unix:path={runtime}/bus"
        self.proc = subprocess.Popen(
            ["dbus-daemon", "--session", f"--address={self.address}", "--nofork", "--nopidfile"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            wait_until("the session bus", lambda: (runtime / "bus").exists(), 10)
        except BaseException:
            self.stop()
            raise

    def stop(self):
        self.proc.terminate()
        try:
            self.proc.wait(5)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()


class Sandbox:
    def __init__(self, out, app_path):
        self.out = Path(out)
        self.out.mkdir(parents=True, exist_ok=True)
        self.app_path = app_path
        # A runtime dir must be short (the hook's socket path is limited to ~100
        # characters) and private: the temp dir is the harness's, not the user's.
        self.root = Path(os.environ.get("E2E_SANDBOX_ROOT") or tempfile.gettempdir()) / f"envio-e2e-{os.getpid()}-{self.out.name}"
        self.runtime = self.root / "run"
        self.runtime.mkdir(parents=True, mode=0o700)
        for d in ("home", "data", "cache", "config"):
            (self.root / d).mkdir()
        self.hook_path = self.runtime / "hook.sock"
        self.compositor = self.bus = None
        try:
            self.compositor = Compositor(self.runtime, self.out)
            self.bus = Bus(self.runtime)
        except BaseException:
            self._teardown()
            raise
        self.proc = None
        self.hook = None
        self.starts = 0

    def env(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith(("DISPLAY", "WAYLAND", "XDG_", "DBUS_"))}
        env.update(
            HOME=str(self.root / "home"),
            XDG_DATA_HOME=str(self.root / "data"),
            XDG_CACHE_HOME=str(self.root / "cache"),
            XDG_CONFIG_HOME=str(self.root / "config"),
            XDG_RUNTIME_DIR=str(self.runtime),
            WAYLAND_DISPLAY=self.compositor.socket,
            DBUS_SESSION_BUS_ADDRESS=self.bus.address,
            QT_QPA_PLATFORM="wayland",
            QT_QUICK_BACKEND="software",
            # The portal theme needs a session bus the sandbox does not have.
            QT_QPA_PLATFORMTHEME="generic",
            QT_WAYLAND_DISABLE_WINDOWDECORATION="1",
            LC_ALL="C.UTF-8",
            ENVIO_E2E_SOCKET=str(self.hook_path),
        )
        return env

    def launch(self):
        """Starts the app (again, after a kill) and waits until its hook answers."""
        self.starts += 1
        log = open(self.out / f"app-{self.starts}.log", "wb")
        self.proc = subprocess.Popen([str(self.app_path)], env=self.env(), stdout=log, stderr=subprocess.STDOUT)
        log.close()

        def up():
            if self.proc.poll() is not None:
                raise Failure(f"the app exited with {self.proc.returncode} before it was up")
            self.hook = Hook(self.hook_path)
            return self.hook.call("ping")

        # The socket is there before the window: ping answers once it is shown.
        deadline = time.monotonic() + scaled(30)
        while True:
            try:
                up()
                return self.hook
            except TimeoutError:
                raise
            except (OSError, Failure) as err:
                if self.proc.poll() is not None or time.monotonic() > deadline:
                    raise Failure(f"the app did not come up: {err}") from None
                time.sleep(0.2)

    def kill(self):
        """kill -9: no chance to save anything on the way out."""
        if self.proc and self.proc.poll() is None:
            self.proc.send_signal(signal.SIGKILL)
            self.proc.wait()
        if self.hook:
            self.hook.close()
        self.hook = None

    def _teardown(self):
        for part in (self.compositor, self.bus):
            if part:
                part.stop()
        if not os.environ.get("E2E_KEEP_SANDBOX"):
            shutil.rmtree(self.root, ignore_errors=True)

    def stop(self):
        self.kill()
        self._teardown()

    def log_tail(self, lines=60):
        text = []
        for path in sorted(self.out.glob("app-*.log")):
            text.append(f"--- {path.name} (last {lines} lines)")
            text += path.read_text(errors="replace").splitlines()[-lines:]
        return "\n".join(text)

    def shot(self, name):
        self.hook.shot(self.out / f"{name}.png")
