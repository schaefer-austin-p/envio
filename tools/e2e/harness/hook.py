"""The client of the app's test hook (qt/e2e_hook.cpp), over a local socket.

One JSON object a line each way. Commands: ping; find {sel}; click {sel, nth};
type {sel, text, nth, replace}; key {key}; get {sel, prop, nth}; shot {path}.
A selector is space-separated steps, each a descendant of the one before: an
objectName (a trailing `*` makes it a prefix) with optional `[prop=value]` or
`[prop~=value]` (contains) tests. Only visible items match.
"""

import json
import socket

from harness.log import Failure, wait_until


class Hook:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(30)
        self.sock.connect(str(path))
        self.buf = b""

    def call(self, cmd, **args):
        self.sock.sendall(json.dumps({"cmd": cmd, **args}).encode() + b"\n")
        while b"\n" not in self.buf:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise Failure("the app closed the hook socket (did it crash?)")
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        reply = json.loads(line)
        if not reply.get("ok"):
            raise Failure(f"hook {cmd} {args}: {reply.get('error')}")
        return reply

    def close(self):
        self.sock.close()

    def count(self, sel):
        return self.call("find", sel=sel)["count"]

    def exists(self, sel):
        return self.count(sel) > 0

    def get(self, sel, prop, nth=0):
        return self.call("get", sel=sel, prop=prop, nth=nth)["value"]

    def wait(self, sel, timeout=20.0):
        """Waits until `sel` is on screen; returns how many items match."""
        return wait_until(f"{sel} on screen", lambda: self.count(sel), timeout)

    def wait_gone(self, sel, timeout=20.0):
        return wait_until(f"{sel} gone", lambda: self.count(sel) == 0, timeout)

    def click(self, sel, nth=0, timeout=20.0):
        """Waits for the item, then clicks its centre as a finger would."""
        self.wait(sel, timeout)
        self.call("click", sel=sel, nth=nth)

    def type(self, sel, text, nth=0, replace=False, timeout=20.0):
        """Types `text` into the item (focused first); replace=True selects what is there first."""
        self.wait(sel, timeout)
        self.call("type", sel=sel, text=text, nth=nth, replace=replace)

    def key(self, name):
        self.call("key", key=name)

    def shot(self, path):
        self.call("shot", path=str(path))

    def wait_text(self, sel, text, prop="text", timeout=20.0):
        """Waits until some item matching `sel` has `text` in its `prop`."""
        return self.wait(f"{sel}[{prop}~={text}]", timeout)
