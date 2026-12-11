"""Write and send: the mail arrives in the recipient's mailbox on the server."""

import pytest
from harness import flows

pytestmark = pytest.mark.phone


def test_send_arrives(box, user, friend, proxies):
    hook = box.launch()
    flows.add_account(hook, user, proxies)
    flows.new_message(hook)
    flows.compose(hook, friend.address, "Lunch on Friday", "Shall we meet at noon?")
    flows.send(hook)
    got = friend.wait_for("INBOX", "Lunch on Friday")
    assert user.address in str(got["From"])
    assert "Shall we meet at noon?" in got.get_body().get_content()
