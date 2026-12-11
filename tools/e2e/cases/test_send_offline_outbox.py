"""Send while offline: the message waits in the Outbox, survives a restart and
goes out once the server is reachable again."""

import pytest
from harness import flows

pytestmark = pytest.mark.phone


def test_send_offline_outbox(box, user, friend, proxies):
    hook = box.launch()
    flows.add_account(hook, user, proxies)

    for p in proxies.values():
        p.cut()
    flows.new_message(hook)
    flows.compose(hook, friend.address, "Sent from the train", "No signal here.")
    flows.send(hook)
    hook.wait("outboxBanner", 30)

    box.kill()
    hook = box.launch()
    hook.wait("outboxBanner", 30)
    assert not friend.has("INBOX", "Sent from the train")

    for p in proxies.values():
        p.up()
    got = friend.wait_for("INBOX", "Sent from the train", timeout=120)
    assert "No signal here." in got.get_body().get_content()
    hook.wait_gone("outboxBanner", 60)
