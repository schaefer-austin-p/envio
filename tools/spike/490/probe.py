#!/usr/bin/env python3
"""Spike #490: an IMAP IDLE listener run as a systemd user service on the phone.

Throwaway. Answers: does an unconfined, non-Lomiri process keep IDLE alive
through screen-off sleep, how late does new mail arrive, and may it post a
Postal card for envio.aps_envio? Logs JSON lines to $LOG (default
~/.cache/envio-notifier-spike/probe.log). Every line carries three clocks:
real, monotonic (stops during suspend) and boottime (keeps running), so
boot - mono grows by exactly the time the SoC spent suspended.

Config comes from the environment (an EnvironmentFile in the unit):
PROBE_HOST, PROBE_PORT, PROBE_USER, PROBE_PASS, PROBE_INSECURE=1 for the
self-signed throwaway Stalwart. Never point this at a real account: the
password sits in a plain file.
"""
import json
import os
import socket
import ssl
import subprocess
import sys
import time

HOST = os.environ["PROBE_HOST"]
PORT = int(os.environ.get("PROBE_PORT", "993"))
USER = os.environ["PROBE_USER"]
PASS = os.environ["PROBE_PASS"]
INSECURE = os.environ.get("PROBE_INSECURE") == "1"
LOG = os.environ.get(
    "PROBE_LOG", os.path.expanduser("~/.cache/envio-notifier-spike/probe.log")
)
APP = os.environ.get("PROBE_APP", "envio.aps_envio")
POSTAL_PATH = "/com/lomiri/Postal/" + APP.split("_")[0].replace(".", "_2e")
HEARTBEAT = 60  # s, a timer that must fire while idle
REIDLE = 25 * 60  # s, below RFC 2177's 29 min
SELF = os.path.abspath(__file__)

os.makedirs(os.path.dirname(LOG), exist_ok=True)


def log(event, **kw):
    line = {
        "ev": event,
        "real": round(time.time(), 3),
        "mono": round(time.clock_gettime(time.CLOCK_MONOTONIC), 3),
        "boot": round(time.clock_gettime(time.CLOCK_BOOTTIME), 3),
        **kw,
    }
    with open(LOG, "a") as f:
        f.write(json.dumps(line) + "\n")


def postal(count):
    card = {
        "envio_local": True,
        "notification": {
            "tag": "spike-490",
            "card": {
                "summary": "Envio spike",
                "body": f"{count} new (probe)",
                "popup": True,
                "persist": True,
            },
        },
    }
    r = subprocess.run(
        ["gdbus", "call", "--session", "--dest", "com.lomiri.Postal",
         "--object-path", POSTAL_PATH, "--method", "com.lomiri.Postal.Post",
         APP, json.dumps(card)],
        capture_output=True, text=True, timeout=10,
    )
    log("postal", rc=r.returncode, out=r.stdout.strip()[:200], err=r.stderr.strip()[:300])


class Imap:
    def __init__(self):
        ctx = ssl.create_default_context()
        if INSECURE:
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
        raw = socket.create_connection((HOST, PORT), timeout=30)
        raw.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
        raw.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPIDLE, 120)
        raw.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPINTVL, 30)
        raw.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPCNT, 4)
        self.s = ctx.wrap_socket(raw, server_hostname=HOST)
        # Own buffer over recv(), not makefile(): a socket.timeout inside
        # makefile().readline() leaves the file object unusable ("cannot
        # read from timed out object"), which broke every IDLE after its
        # first 60 s heartbeat in the first night run.
        self.buf = b""
        self.n = 0
        self.line()  # greeting

    def line(self):
        while b"\n" not in self.buf:
            data = self.s.recv(4096)  # socket.timeout keeps self.buf intact
            if not data:
                raise ConnectionError("server closed")
            self.buf += data
        b, self.buf = self.buf.split(b"\n", 1)
        return b.decode("utf-8", "replace").rstrip("\r\n")

    def cmd(self, text):
        self.n += 1
        tag = f"p{self.n}"
        self.s.sendall(f"{tag} {text}\r\n".encode())
        out = []
        while True:
            l = self.line()
            if l.startswith(tag + " "):
                if not l.split(" ", 2)[1] == "OK":
                    raise RuntimeError(l)
                return out
            out.append(l)


def exists_of(lines, current):
    for l in lines:
        p = l.split()
        if len(p) == 3 and p[0] == "*" and p[2] == "EXISTS":
            current = int(p[1])
    return current


def session():
    c = Imap()
    pw = PASS.replace("\\", "\\\\").replace('"', '\\"')
    c.cmd(f'LOGIN "{USER}" "{pw}"')
    exists = exists_of(c.cmd("SELECT INBOX"), 0)
    log("connected", exists=exists)
    while True:
        c.n += 1
        tag = f"p{c.n}"
        c.s.sendall(f"{tag} IDLE\r\n".encode())
        if not c.line().startswith("+"):
            raise RuntimeError("no IDLE continuation")
        started = time.clock_gettime(time.CLOCK_BOOTTIME)
        last_hb = started
        c.s.settimeout(HEARTBEAT)
        while True:
            try:
                l = c.line()
            except socket.timeout:
                l = None
            now = time.clock_gettime(time.CLOCK_BOOTTIME)
            if l is not None:
                new = exists_of([l], exists)
                if new > exists:
                    log("exists", exists=new, delta=new - exists)
                    if os.environ.get("PROBE_POSTAL", "1") == "1":
                        postal(new - exists)
                exists = new
            if now - last_hb >= HEARTBEAT - 1:
                last_hb = now
                log("hb")
                if not os.path.exists(SELF):
                    log("self-gone")
                    sys.exit(0)
            if now - started >= REIDLE:
                break
        c.s.settimeout(30)
        c.s.sendall(b"DONE\r\n")
        while True:
            l = c.line()
            exists = exists_of([l], exists)
            if l.startswith(tag + " "):
                break
        log("reidle", exists=exists)


def main():
    try:
        aa = open("/proc/self/attr/current").read().strip()
    except OSError as e:
        aa = f"?{e}"
    log("start", pid=os.getpid(), aa=aa)
    backoff = 5
    while True:
        try:
            session()
            backoff = 5
        except Exception as e:  # noqa: BLE001 - a spike logs and retries
            log("error", err=f"{type(e).__name__}: {e}"[:300], backoff=backoff)
            time.sleep(backoff)
            backoff = min(backoff * 2, 300)


if __name__ == "__main__":
    main()
