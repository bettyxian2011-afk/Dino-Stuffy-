from fossilai.acquire.rights import is_reusable_license


def test_cc0_allowed():
    decision = is_reusable_license("CC0")
    assert decision.allowed
    assert decision.reason.startswith("allow")


def test_missing_blocked():
    decision = is_reusable_license(None)
    assert not decision.allowed
    assert decision.reason == "missing_license"


def test_restricted_blocked():
    decision = is_reusable_license("All rights reserved")
    assert not decision.allowed
