"""Reply and forward keep the quoted text and the threading headers, read back
from the server."""

import pytest
from harness import flows

pytestmark = pytest.mark.phone

ORIGINAL = "<orig-e2e-reply@envio.test>"


def body_of(msg):
    return msg.get_body().get_content()


def test_reply_forward_threading(box, user, friend, proxies):
    user.append(
        "INBOX",
        "Plans for the weekend",
        "Let us hike on Saturday.",
        sender=friend.address,
        extra={"Message-ID": ORIGINAL},
    )
    hook = box.launch()
    flows.add_account(hook, user, proxies)

    flows.open_message(hook, "Plans for the weekend")
    flows.tap_until(hook, "reply", flows.COMPOSE_READY)
    hook.type("bodyField textBlockInput", "Saturday works for me.")
    flows.send(hook)
    got = friend.wait_for("INBOX", "Re: Plans for the weekend")
    assert str(got["In-Reply-To"]) == ORIGINAL
    assert ORIGINAL in str(got["References"])
    assert "Saturday works for me." in body_of(got)
    assert "Let us hike on Saturday." in body_of(got)

    # Sending a reply leaves the reader of the original open.
    flows.tap_until(hook, "forward", flows.COMPOSE_READY)
    hook.type("to fieldInput", friend.address + "\n")
    hook.type("bodyField textBlockInput", "FYI")
    flows.send(hook)
    got = friend.wait_for("INBOX", "Fwd: Plans for the weekend")
    assert "FYI" in body_of(got)
    assert "Let us hike on Saturday." in body_of(got)
