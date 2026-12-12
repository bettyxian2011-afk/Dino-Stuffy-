import pytest

from fossilai.labels import derive_section, validate_section
from fossilai.review.rules import LabelProposal, apply_rules


@pytest.mark.parametrize(
    ("labels", "expected"),
    [
        (("fossil", "vertebrate", "tooth", "Otodus megalodon"), ("shark_tooth", "megatooth")),
        (("fossil", "vertebrate", "tooth", "Lamna sp"), ("shark_tooth", "other_shark")),
        (("fossil", "vertebrate", "tooth", "Smilodon neogaeus"), ("fossil", "")),
        (("fossil", "vertebrate", "tooth", "Myliobatis"), ("fossil", "")),
        (("fossil", "trace", "track", "Grallator"), ("footprint", "")),
        (("fossil", "trace", "burrow_trail", ""), ("fossil", "")),
        # A pressed plant or modern shell is not rock.
        (("non_fossil", "", "", "Iris"), ("", "")),
        (("uncertain", "", "", ""), ("", "")),
    ],
)
def test_derive_section(labels, expected):
    assert derive_section(*labels) == expected


def test_validate_section():
    ok = [
        ("rock", "shale", "non_fossil", None, None),
        ("shark_tooth", "", "fossil", "vertebrate", "tooth"),
        ("footprint", "theropod", "fossil", "trace", "track"),
        ("", "", "non_fossil", None, None),
    ]
    bad = [
        ("rock", "", "fossil", "plant", "wood"),
        ("shark_tooth", "shale", "fossil", "vertebrate", "tooth"),
        ("shark_tooth", "", "fossil", "vertebrate", "bone"),
        ("fossil", "", "fossil", "trace", "track"),
        ("", "", "fossil", "plant", "wood"),
        ("teeth", "", "fossil", "vertebrate", "tooth"),
    ]
    for row in ok:
        assert validate_section(*row) == [], row
    for row in bad:
        assert validate_section(*row), row


def _review(**labels):
    return apply_rules(LabelProposal(confidence="high", **labels), page_text="Paleobiology fossil")


def test_known_shark_tooth_passes():
    result = _review(
        section="shark_tooth",
        status="fossil",
        group="vertebrate",
        morphology="tooth",
        taxon="Hemipristis serra",
    )
    assert (result.proposal.section, result.proposal.subtype) == ("shark_tooth", "snaggletooth")
    assert result.audit is False


@pytest.mark.parametrize(
    ("section", "taxon"),
    [("shark_tooth", "Unknown"), ("fossil", "Otodus megalodon")],
)
def test_shark_disagreement_goes_to_a_person(section, taxon):
    result = _review(
        section=section, status="fossil", group="vertebrate", morphology="tooth", taxon=taxon
    )
    assert result.audit is True


def test_track_is_always_a_footprint():
    result = _review(section="fossil", status="fossil", group="trace", morphology="track")
    assert result.proposal.section == "footprint"


def test_modern_shell_has_no_section_but_rock_does():
    assert _review(section="fossil", status="non_fossil").proposal.section == ""
    rock = _review(section="rock", subtype="shale", status="non_fossil").proposal
    assert (rock.section, rock.subtype) == ("rock", "shale")
