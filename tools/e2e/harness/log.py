"""Waiting, with a deadline that grows on a slow machine (E2E_TIME_SCALE)."""

import os
import time


class Failure(AssertionError):
    """A case's check that did not hold, with what the harness saw."""


def scaled(seconds):
    return seconds * float(os.environ.get("E2E_TIME_SCALE", "1"))


def wait_until(what, check, timeout=20.0, every=0.1):
    """Calls `check` until it returns something truthy, and returns that.
    Fails with `what` after `timeout` s (scaled)."""
    deadline = time.monotonic() + scaled(timeout)
    last = None
    while True:
        try:
            last = check()
        except TimeoutError:  # the per-case alarm (conftest) is not "not there yet"
            raise
        except (OSError, Failure) as err:  # a hook not up yet, an item not there yet
            last = err
        else:
            if last:
                return last
        if time.monotonic() > deadline:
            raise Failure(f"timed out waiting for {what} (last: {last!r})")
        time.sleep(every)
