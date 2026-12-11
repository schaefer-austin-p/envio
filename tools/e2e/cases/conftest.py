"""The runner: what tools/e2e/run.sh promises, on pytest.

Cases are `test_<name>.py` here, with `-` in a case's name as `_`; E2E_CASES
picks some by name. Each case gets a sandbox (harness/sandbox.py), a Stalwart
user of its own and a deadline. A run fails if a case failed, if none passed
(all skipped: a run that checked nothing is not a pass), and with E2E_STRICT=1
(CI) if any skipped.
"""

import os
import signal
import sys
from pathlib import Path

import pytest
from harness.log import scaled
from harness.proxy import Proxy
from harness.sandbox import Sandbox
from harness.server import User, settings

TIMEOUT = scaled(int(os.environ.get("E2E_TIMEOUT", "120")))
PHONE = os.environ.get("E2E_TARGET") == "phone"
STRICT = os.environ.get("E2E_STRICT") == "1"


class Tally:
    passed = skipped = failed = 0


def case_name(item):
    return item.originalname.removeprefix("test_").replace("_", "-")


def pytest_collection_modifyitems(config, items):
    wanted = os.environ.get("E2E_CASES", "").split()
    cases = [i for i in items if i.fspath.dirname == str(Path(__file__).parent)]
    if wanted:
        known = {case_name(i) for i in cases}
        unknown = [n for n in wanted if n not in known]
        if unknown:
            raise pytest.UsageError(f"no case {unknown} (cases: {' '.join(sorted(known))})")
        keep = [i for i in items if i not in cases or case_name(i) in wanted]
        config.hook.pytest_deselected(items=[i for i in items if i not in keep])
        items[:] = keep
    if PHONE:
        why = "the phone driver is not built yet (E2E_TARGET=phone)"
        for i in cases:
            if i in items:
                i.add_marker(pytest.mark.skip(reason=why))


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_call(item):
    """A case past TIMEOUT fails with TimeoutError."""

    def expired(*_):
        raise TimeoutError(f"{case_name(item)} timed out after {TIMEOUT:g} s")

    signal.signal(signal.SIGALRM, expired)
    signal.setitimer(signal.ITIMER_REAL, TIMEOUT)
    try:
        yield
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_makereport(item, call):
    outcome = yield
    report = outcome.get_result()
    box = item.funcargs.get("box") if hasattr(item, "funcargs") else None
    if report.when == "call" and report.failed and box is not None:
        try:
            box.shot("failed")
        except Exception:  # the app may be gone: the log tells why
            pass
        report.sections.append(("the app's log", box.log_tail()))
    if report.when == "call" and box is not None:
        Tally.passed += report.passed
        Tally.failed += report.failed
    if report.skipped and report.when in ("setup", "call"):
        Tally.skipped += 1


def pytest_sessionfinish(session, exitstatus):
    if session.config.option.collectonly or Tally.failed:
        return
    if Tally.passed == 0 and exitstatus == 0:
        sys.stderr.write("no case passed: a run that checked nothing is not a pass\n")
        session.exitstatus = 1
    elif STRICT and Tally.skipped:
        sys.stderr.write(f"{Tally.skipped} case(s) skipped, and E2E_STRICT=1\n")
        session.exitstatus = 1


@pytest.fixture
def user(request):
    """The Stalwart user of this case: the case's place in the run, from e2e01."""
    cases = [i for i in request.session.items if i.fspath.dirname == str(Path(__file__).parent)]
    me = User(cases.index(request.node) + 1)
    me.empty()
    return me


@pytest.fixture
def friend(user):
    """A second Stalwart user (the correspondent), also clean; its number is
    the case's plus 8 (the cases are fewer than that)."""
    other = User(user.number + 8)
    other.empty()
    return other


@pytest.fixture
def proxies():
    """Forwarders to Stalwart's IMAP and submission ports; the app is pointed at
    these, so a case can cut the server off and bring it back (harness/proxy.py)."""
    srv = settings()
    p = {"imap": Proxy(srv["host"], srv["imap"]), "smtp": Proxy(srv["host"], srv["submission"])}
    yield p
    for one in p.values():
        one.cut()


@pytest.fixture
def box(request):
    """A sandbox for the case, the app not yet started."""
    out = Path(os.environ["E2E_RUN_DIR"]) / case_name(request.node)
    sandbox = Sandbox(out, os.environ["E2E_APP"])
    yield sandbox
    sandbox.stop()
