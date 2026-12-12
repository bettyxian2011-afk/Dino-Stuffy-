from fossilai.review.gemini_labeler import _extract_json_object
from fossilai.review.rules import LabelProposal, apply_rules, parse_model_json


def test_herbarium_forced_non_fossil():
    proposal = LabelProposal(
        status="fossil",
        group="plant",
        morphology="wood",
        confidence="high",
        rationale="looks woody",
    )
    page = (
        "Catalog: Angiosperms. Pressed specimen. Osmorhiza chilensis. "
        "Collected at the Petrified Forest. Herbarium sheet."
    )
    result = apply_rules(proposal, page_text=page, page_ok=True)
    assert result.proposal.status == "non_fossil"
    assert result.proposal.group == ""
    assert result.proposal.morphology == ""


def test_seed_fern_not_reproductive():
    proposal = LabelProposal(
        status="fossil",
        group="plant",
        morphology="reproductive_structure",
        confidence="high",
    )
    page = "Fossil Seed Fern. Alethopteris serlii. Paleobiology."
    result = apply_rules(proposal, page_text=page, page_ok=True)
    assert result.proposal.morphology == "leaf_frond"
    assert result.proposal.group == "plant"
    assert result.audit is True  # name trap → human audit


def test_dicot_leaf_forces_leaf_frond():
    proposal = LabelProposal(
        status="fossil",
        group="plant",
        morphology="wood",
        confidence="high",
    )
    page = (
        "Paleobiology. Fragment of fossilized impressions of a dicot leaf left in rock."
    )
    result = apply_rules(proposal, page_text=page, page_ok=True)
    assert result.proposal.morphology == "leaf_frond"
    assert result.audit is True


def test_clean_high_confidence_no_audit():
    proposal = LabelProposal(
        status="fossil",
        group="invertebrate",
        morphology="trilobite",
        confidence="high",
        completeness="complete",
    )
    page = "Paleobiology. Trilobite fossil specimen. Flexicalymene."
    result = apply_rules(proposal, page_text=page, page_ok=True)
    assert result.audit is False
    assert result.proposal.status == "fossil"


def test_non_fossil_blanks_group():
    proposal = LabelProposal(
        status="non_fossil",
        group="plant",
        morphology="leaf_frond",
        confidence="high",
    )
    result = apply_rules(proposal, page_text="modern shell photo", page_ok=True)
    assert result.proposal.group == ""
    assert result.proposal.morphology == ""


def test_parse_model_json_and_fences():
    data = parse_model_json(
        {
            "status": "fossil",
            "group": "vertebrate",
            "morphology": "tooth",
            "completeness": "fragment",
            "confidence": "high",
            "conflicts": ["x"],
        }
    )
    assert data.morphology == "tooth"
    assert data.conflicts == ["x"]
    obj = _extract_json_object('```json\n{"status":"uncertain","confidence":"low"}\n```')
    assert obj["status"] == "uncertain"
