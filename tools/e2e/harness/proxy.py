"""A TCP forwarder in front of one Stalwart port that a case can cut and bring
back on the same port: how the offline case makes the server unreachable
without touching the container (it works the same on a local Docker and on
CI's dind daemon). TLS passes through untouched, so the certificate the app
pins is the server's own."""

import socket
import threading


class Proxy:
    def __init__(self, host, target_port):
        self.host, self.target_port = host, target_port
        self.listener = None
        self.conns = []
        self.lock = threading.Lock()
        self.port = 0
        self.up()

    def up(self):
        """Starts listening, on the port it had before if it had one."""
        s = socket.socket()
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("127.0.0.1", self.port))
        s.listen(16)
        self.port = s.getsockname()[1]
        self.listener = s
        threading.Thread(target=self._accept, args=(s,), daemon=True).start()

    def cut(self):
        """Stops listening and drops every open connection: connecting fails."""
        s, self.listener = self.listener, None
        if s is not None:
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            s.close()
        with self.lock:
            conns, self.conns = self.conns, []
        for c in conns:
            try:
                c.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            c.close()

    def _accept(self, s):
        while True:
            try:
                client, _ = s.accept()
            except OSError:
                return
            try:
                server = socket.create_connection((self.host, self.target_port), timeout=10)
            except OSError:
                client.close()
                continue
            with self.lock:
                self.conns += [client, server]
            for a, b in ((client, server), (server, client)):
                threading.Thread(target=self._pipe, args=(a, b), daemon=True).start()

    @staticmethod
    def _pipe(a, b):
        try:
            while data := a.recv(65536):
                b.sendall(data)
        except OSError:
            pass
        for s in (a, b):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
