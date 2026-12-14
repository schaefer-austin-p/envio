"""The UI steps the cases share, written as a person takes them: by what is on
screen (objectName), never by pixels."""

from harness.log import Failure, wait_until

# The compose page once the core has filled it (a reply's recipients and
# quote, a draft's text). Text typed before that is overwritten by the fill
# (#542), as an empty To that then refuses Send.
COMPOSE_READY = "composePage[filled=true]"


def type_field(hook, field, text, replace=False):
    """Types into a Field (its inner `fieldInput`)."""
    hook.type(f"{field} fieldInput", text, replace=replace)


def add_account(hook, user, proxies):
    """The wizard's manual path against the case's Stalwart (through its
    proxies): provider Other, address, servers, trust the certificate, done.
    Leaves the app on the Inbox."""
    hook.click("provider_other")
    type_field(hook, "emailField", user.address)
    hook.click("manualButton")
    type_field(hook, "imapHost", "127.0.0.1")
    # The port field starts at 993: replace it.
    type_field(hook, "imapPort", str(proxies["imap"].port), replace=True)
    hook.click("imapStarttls")
    type_field(hook, "smtpHost", "127.0.0.1")
    type_field(hook, "smtpPort", str(proxies["smtp"].port), replace=True)
    type_field(hook, "username", user.name, replace=True)
    type_field(hook, "serversPassword", user.password)
    hook.click("connectButton")
    # Stalwart's certificate is self-signed: the app asks twice (IMAP, SMTP).
    for _ in range(2):
        wait_until(
            "the certificate dialog or the options step",
            lambda: hook.exists("secondaryAction") or hook.exists("doneButton"),
            30,
        )
        if hook.exists("secondaryAction"):
            hook.click("secondaryAction")
        else:
            break
    hook.click("doneButton", timeout=30)
    hook.wait("inboxPage", 30)


def tap_until(hook, sel, result):
    """Taps `sel` until `result` is on screen. A tap right after a page change
    can land while the page still slides in and miss; a person taps again."""
    hook.wait(sel, 60)

    def done():
        if hook.exists(result):
            return True
        hook.click(sel)
        # Give the tap time to show its result before a second one (which
        # would undo a toggle such as a sheet).
        try:
            hook.wait(result, 3)
        except Failure:
            return False
        return True

    wait_until(f"{result} after tapping {sel}", done, 30, every=0.5)


def tap_until_gone(hook, sel, page):
    """Taps `sel` until `page` has closed (the same patience as tap_until)."""
    hook.wait(sel, 60)

    def done():
        if not hook.exists(page):
            return True
        hook.click(sel)
        try:
            hook.wait_gone(page, 3)
        except Failure:
            return False
        return True

    wait_until(f"{page} to close after tapping {sel}", done, 30, every=0.5)


def open_message(hook, subject):
    """Opens the inbox row with this subject and waits for the reader."""
    tap_until(hook, f"rowSubject[text={subject}]", "readerPage")
    hook.wait("bodyText", 20)


def open_folder(hook, name):
    """Opens the drawer and picks a folder of the account (Inbox, Drafts, ...)."""
    tap_until(hook, "menuButton", "outboxRow")
    hook.click(f"folder-* folderLabel[text={name}]")
    hook.wait_gone("outboxRow", 10)


def open_compose(hook, sel):
    """Taps `sel` (New message, Reply, Forward, a draft) until the compose page
    is open, then waits for the core to fill it. Tapping again while the page
    is open but not filled yet would open a second compose."""
    tap_until(hook, sel, "composePage")
    hook.wait(COMPOSE_READY, 20)


def new_message(hook):
    open_compose(hook, "newMessage")


def compose(hook, to, subject, body):
    """Fills a new message (the compose page is already open)."""
    hook.wait(COMPOSE_READY, 20)
    if to:
        hook.type("to fieldInput", to + "\n")
    type_field(hook, "subjectField", subject)
    hook.type("bodyField textBlockInput", body)


def send(hook):
    """Taps Send; the compose page closes."""
    def sent():
        if not hook.exists("composePage"):
            return True
        hook.click("sendButton")
        try:
            hook.wait_gone("composePage", 3)
        except Failure:
            return False
        return True

    wait_until("the compose page to close after Send", sent, 30, every=0.5)
