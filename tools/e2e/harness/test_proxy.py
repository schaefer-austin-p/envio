"""The proxy the offline case relies on: it forwards, refuses once cut, and
forwards again on the same port after `up`."""

import socket
import threading

import pytest
from harness.proxy import Proxy


@pytest.fixture
def echo():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    s.listen(4)

    def serve():
        while True:
            try:
                c, _ = s.accept()
            except OSError:
                return
            c.sendall(c.recv(100).upper())
            c.close()

    threading.Thread(target=serve, daemon=True).start()
    yield s.getsockname()[1]
    s.close()


def ask(port):
    with socket.create_connection(("127.0.0.1", port), timeout=5) as c:
        c.sendall(b"ping")
        return c.recv(100)


def test_cut_and_up_keep_the_port(echo):
    p = Proxy("127.0.0.1", echo)
    port = p.port
    assert ask(port) == b"PING"
    p.cut()
    with pytest.raises(OSError):
        ask(port)
    p.up()
    assert p.port == port
    assert ask(port) == b"PING"
    p.cut()
