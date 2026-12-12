from fossilai.labels import load_labels, validate_label_triplet


def test_labels_load():
    data = load_labels()
    assert "fossil" in data["status"]
    assert "trilobite" in data["morphology"]["invertebrate"]


def test_morphology_group_consistency():
    problems = validate_label_triplet("fossil", "invertebrate", "trilobite")
    assert problems == []
    problems = validate_label_triplet("fossil", "vertebrate", "trilobite")
    assert any("not valid for group" in p for p in problems)
