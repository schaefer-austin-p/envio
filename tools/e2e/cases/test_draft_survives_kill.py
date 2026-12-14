"""A draft survives kill -9 about a second after the last keystroke."""

import time

import pytest
from harness import flows

pytestmark = pytest.mark.phone


def test_draft_survives_kill(box, user, proxies):
    hook = box.launch()
    flows.add_account(hook, user, proxies)
    flows.new_message(hook)
    flows.compose(hook, "", "Unfinished thought", "Dear friend, this was typed and then")
    time.sleep(1.2)  # not scaled: "saved within about 1 s" is the rule under test
    box.kill()

    hook = box.launch()
    hook.wait("inboxPage", 30)
    flows.open_folder(hook, "Drafts")
    flows.tap_until(hook, "rowSubject[text=Unfinished thought]", flows.COMPOSE_READY)
    hook.wait_text("bodyField textBlockInput", "Dear friend, this was typed and then")
    hook.wait_text("subjectField fieldInput", "Unfinished thought")
