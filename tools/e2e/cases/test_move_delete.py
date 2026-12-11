"""Move a message to a folder and delete another: the server shows both."""

import pytest
from harness import flows

pytestmark = pytest.mark.phone


def test_move_delete(box, user, proxies):
    user.create_folder("Receipts")
    user.append("INBOX", "Your receipt", "Total: 12 EUR")
    user.append("INBOX", "Spam you do not want", "Buy now")
    hook = box.launch()
    flows.add_account(hook, user, proxies)

    flows.open_message(hook, "Your receipt")
    flows.tap_until(hook, "act-more", "moreMove")
    flows.tap_until(hook, "moreMove", "folderLabel[text=Receipts]")
    hook.click("folderLabel[text=Receipts]")
    user.wait_for("Receipts", "Your receipt")
    user.wait_gone("INBOX", "Your receipt")

    flows.open_message(hook, "Spam you do not want")
    flows.tap_until_gone(hook, "act-delete", "readerPage")
    user.wait_for(user.folder("Trash"), "Spam you do not want")
    user.wait_gone("INBOX", "Spam you do not want")
