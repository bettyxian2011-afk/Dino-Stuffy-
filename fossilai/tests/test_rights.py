import pytest

from fossilai.acquire.gbif import extract_media_hits
from fossilai.acquire.rights import format_attribution, is_reusable_license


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


@pytest.mark.parametrize(
    ("value", "allowed"),
    [
        ("http://creativecommons.org/licenses/by/4.0/", True),
        ("https://creativecommons.org/licenses/by/4.0/legalcode", True),
        ("CC-BY 4.0", True),
        ("CC_BY_4_0", True),
        ("http://creativecommons.org/licenses/by-nc/4.0/", False),
        ("http://creativecommons.org/licenses/by-nc-sa/3.0/", False),
        ("http://creativecommons.org/licenses/by-sa/4.0/", False),
        ("CC BY-ND 4.0", False),
        ("CC_BY_NC_4_0", False),
    ],
)
def test_cc_by_variants(value, allowed):
    assert is_reusable_license(value).allowed is allowed


def test_cc_by_is_off_unless_configured():
    assert not is_reusable_license("CC BY 4.0", {}).allowed


def test_cc_by_credit_names_the_license():
    url = "http://creativecommons.org/licenses/by/4.0/"
    assert url in format_attribution(source="gbif", title="Otodus", license_value=url)


def test_gbif_image_does_not_inherit_record_license():
    occurrence = {
        "key": 1,
        "license": "http://creativecommons.org/publicdomain/zero/1.0/",
        "media": [{"type": "StillImage", "identifier": "https://example.com/a.jpg"}],
    }
    (hit,) = extract_media_hits(occurrence)
    assert not is_reusable_license(hit.license).allowed
