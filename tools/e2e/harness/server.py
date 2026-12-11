"""The throwaway Stalwart (crates/envio-net/tests/stalwart/up.sh) as the cases
see it: settings from the environment, one user per case, and a read-back
over IMAP that does not go through the app."""

import email
import email.message
import email.policy
import email.utils
import imaplib
import os
import re
import ssl
import time

from harness.log import Failure, wait_until

# up.sh creates e2e01 to e2e16, secret <name>-secret-1.
USERS = 16


def settings():
    try:
        return {
            "host": os.environ["STALWART_HOST"],
            "imap": int(os.environ["STALWART_IMAP_PORT"]),
            "submission": int(os.environ["STALWART_SUBMISSION_PORT"]),
        }
    except KeyError as err:
        raise Failure(f"{err} is not set: run under `cargo make e2e-docker` (it starts Stalwart)") from None


class User:
    """A Stalwart account of the case's own."""

    def __init__(self, number):
        if not 1 <= number <= USERS:
            raise Failure(f"only {USERS} cases fit the {USERS} Stalwart users up.sh creates")
        self.number = number
        self.name = f"e2e{number:02d}"
        self.password = f"{self.name}-secret-1"
        self.address = f"{self.name}@envio.test"
        self.srv = settings()

    def imap(self):
        """A logged-in IMAP connection (STARTTLS; the certificate is Stalwart's own)."""
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        conn = imaplib.IMAP4(self.srv["host"], self.srv["imap"])
        conn.starttls(ctx)
        conn.login(self.name, self.password)
        return conn

    def folder(self, role):
        """The server's name of the folder with this special use (\\Sent, \\Trash, ...)."""
        conn = self.imap()
        try:
            _, lines = conn.list()
        finally:
            conn.logout()
        for line in lines:
            m = re.match(r'^\((?P<flags>[^)]*)\) (?:"[^"]*"|NIL) (?P<name>.*)$', line.decode())
            if m and f"\\{role}" in m["flags"].split():
                return m["name"].strip('"')
        raise Failure(f"no {role} folder on the server: {lines}")

    def append(self, folder, subject, body, sender="friend@envio.test", extra=None):
        """Files a message in `folder` as if it had arrived (no SMTP involved)."""
        msg = email.message.EmailMessage()
        msg["From"], msg["To"], msg["Subject"] = sender, self.address, subject
        msg["Date"] = email.utils.formatdate()
        extra = extra or {}
        if "Message-ID" not in extra:
            msg["Message-ID"] = f"<seed-{int(time.time() * 1000)}@envio.test>"
        for k, v in extra.items():
            msg[k] = v
        msg.set_content(body)
        conn = self.imap()
        try:
            conn.append(folder, "", imaplib.Time2Internaldate(time.time()), msg.as_bytes())
        finally:
            conn.logout()

    def messages(self, folder):
        """Every message in `folder`, parsed, oldest first."""
        conn = self.imap()
        try:
            status, _ = conn.select(f'"{folder}"', readonly=True)
            if status != "OK":
                return []
            _, ids = conn.search(None, "ALL")
            out = []
            for i in ids[0].split():
                _, data = conn.fetch(i, "(RFC822)")
                out.append(email.message_from_bytes(data[0][1], policy=email.policy.default))
            return out
        finally:
            conn.logout()

    def create_folder(self, name):
        conn = self.imap()
        try:
            conn.create(f'"{name}"')
        finally:
            conn.logout()

    def empty(self):
        """Deletes every message in every folder: a rerun against a Stalwart
        that already ran the case (CI's is fresh) starts clean."""
        conn = self.imap()
        try:
            _, lines = conn.list()
            for line in lines:
                m = re.match(r'^\((?P<flags>[^)]*)\) (?:"[^"]*"|NIL) (?P<name>.*)$', line.decode())
                if not m or "\\Noselect" in m["flags"]:
                    continue
                if conn.select(m["name"])[0] == "OK":
                    conn.store("1:*", "+FLAGS", "\\Deleted")
                    conn.expunge()
        finally:
            conn.logout()

    def has(self, folder, subject):
        return any(str(m["Subject"]) == subject for m in self.messages(folder))

    def wait_for(self, folder, subject, timeout=60.0):
        """Waits until `folder` holds a message whose subject is `subject`; returns it."""

        def found():
            return next((m for m in self.messages(folder) if str(m["Subject"]) == subject), None)

        return wait_until(f"'{subject}' in {folder} on the server", found, timeout, every=1.0)

    def wait_gone(self, folder, subject, timeout=60.0):
        return wait_until(
            f"'{subject}' gone from {folder} on the server",
            lambda: all(str(m["Subject"]) != subject for m in self.messages(folder)),
            timeout,
            every=1.0,
        )
