"""TEMPORARY (PR #529 proof, reverted next commit): fail on purpose so CI runs the failure-artifact upload."""


def test_forced_fail(box):
    box.launch()
    assert False, "forced failure to exercise the CI artifact upload"
