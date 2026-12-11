"""Add an account, sync, open a message."""

import pytest
from harness import flows

pytestmark = pytest.mark.phone


def test_add_account_sync_open(box, user, proxies):
    user.append("INBOX", "Hello from the server", "The quick brown fox.\nSecond line.")
    hook = box.launch()
    flows.add_account(hook, user, proxies)
    flows.open_message(hook, "Hello from the server")
    hook.wait_text("bodyText", "The quick brown fox.")
