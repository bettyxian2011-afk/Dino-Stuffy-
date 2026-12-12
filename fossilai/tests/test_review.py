from pathlib import Path

import pandas as pd

from fossilai.dataset.review import (
    apply_verified_reviews,
    build_review_frame,
    coverage_report,
    validate_review_row,
)


def test_build_review_frame_blanks_verified_columns(tmp_path: Path):
    img = tmp_path / "raw" / "a.jpg"
    img.parent.mkdir(parents=True)
    img.write_bytes(b"fake")
    manifest = pd.DataFrame(
        [
            {
                "image_id": "img1",
                "specimen_id": "sp1",
                "source": "smithsonian",
                "local_path": str(img),
                "source_url": "https://example.com",
                "license": "CC0",
                "taxon": "Trilobita",
                "status": "fossil",
                "group": "invertebrate",
                "morphology": "trilobite",
            }
        ]
    )
    review = build_review_frame(manifest, root=tmp_path, absolute_paths=True)
    assert review.loc[0, "suggested_group"] == "invertebrate"
    assert review.loc[0, "status"] == ""
    assert review.loc[0, "verification"] == ""
    assert review.loc[0, "file_exists"] == "yes"
    assert Path(review.loc[0, "local_path"]).is_absolute()
    assert review.loc[0, "open_image"].startswith("=HYPERLINK(")


def test_validate_and_apply_verified(tmp_path: Path):
    raw = tmp_path / "data" / "raw" / "sp1"
    raw.mkdir(parents=True)
    src = raw / "img1.jpg"
    src.write_bytes(b"jpeg-bytes")
    review = pd.DataFrame(
        [
            {
                "image_id": "img1",
                "specimen_id": "sp1",
                "source": "smithsonian",
                "local_path": str(src),
                "source_url": "",
                "license": "CC0",
                "attribution": "credit line",
                "section": "fossil",
                "subtype": "",
                "taxon": "Elrathia",
                "suggested_status": "fossil",
                "suggested_group": "invertebrate",
                "suggested_morphology": "trilobite",
                "status": "fossil",
                "group": "invertebrate",
                "morphology": "trilobite",
                "verification": "expert",
                "completeness": "complete",
                "reviewer_notes": "ok",
            }
        ]
    )
    assert validate_review_row(review.iloc[0].to_dict()) == []
    verified_root = tmp_path / "data" / "verified"
    result = apply_verified_reviews(
        review,
        raw_root=tmp_path / "data" / "raw",
        verified_root=verified_root,
    )
    assert len(result["accepted"]) == 1
    assert result["accepted"][0]["section"] == "fossil"
    assert result["accepted"][0]["attribution"] == "credit line"
    assert (verified_root / "sp1" / "img1.jpg").is_file()


def test_coverage_is_per_section():
    groups = ["vertebrate", "invertebrate", "plant", "trace", "other"]
    frame = pd.DataFrame(
        {
            "section": ["fossil"] * 5 + ["shark_tooth"] * 2 + [""],
            "subtype": [""] * 5 + ["megatooth", ""] + [""],
            "group": groups + ["vertebrate"] * 2 + [""],
        }
    )
    targets = {"fossil": 5, "shark_tooth": 5}
    report = coverage_report(frame, targets)
    assert report["lookalikes"] == 1
    assert report["sections"]["fossil"]["ready"] is True
    assert report["sections"]["shark_tooth"]["ready"] is False
    assert report["sections"]["shark_tooth"]["subtypes"] == {"megatooth": 1, "unset": 1}

    no_lookalikes = coverage_report(frame[frame["section"] != ""], targets)
    assert no_lookalikes["sections"]["fossil"]["ready"] is False
