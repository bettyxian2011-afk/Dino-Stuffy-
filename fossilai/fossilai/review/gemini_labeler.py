"""Gemini vision labeler for assisted review."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

from fossilai.labels import all_morphology_labels, load_labels
from fossilai.review.rules import LabelProposal, parse_model_json

# Prefer a fast flash-lite for batch review; override with GEMINI_MODEL if needed.
DEFAULT_MODEL = "gemini-3.5-flash-lite"


def _load_image_bytes_resized(image_path: Path, *, max_side: int = 1280) -> bytes:
    """Downscale large museum JPEGs before upload to cut latency/cost."""
    from io import BytesIO

    from PIL import Image

    with Image.open(image_path) as img:
        img = img.convert("RGB")
        w, h = img.size
        scale = min(1.0, float(max_side) / float(max(w, h)))
        if scale < 1.0:
            img = img.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.Resampling.LANCZOS)
        buf = BytesIO()
        img.save(buf, format="JPEG", quality=85, optimize=True)
        return buf.getvalue()


SYSTEM_INSTRUCTIONS = """You label museum specimen photos for FossilAI training review.
Return ONLY valid JSON (no markdown fences) with keys:
section, subtype, status, group, morphology, completeness, taxon, confidence,
rationale, conflicts.

section: fossil | rock | shark_tooth | footprint | ""
  (blank for modern shells, pressed plants, tools, or when uncertain)
subtype: must match the section; blank if section is fossil or blank, or unsure

status: fossil | non_fossil | uncertain
group: vertebrate | invertebrate | plant | trace | other | "" 
  (blank if status is non_fossil)
morphology: must match group enums; blank if non_fossil or group=other
completeness: complete | fragment | unknown
taxon: free text from page if reliable, else ""
confidence: high | low
rationale: one short sentence
conflicts: array of short strings (empty if none)

Rules:
- Herbarium sheets / living plants / modern Angiosperm catalogs → non_fossil (blank group/morphology).
- Place names like "Petrified Forest" alone do NOT make a specimen a fossil.
- A loose shark tooth → shark_tooth. Ray plates, other animals' teeth, and jaws
  with teeth still in place → fossil.
- A footprint or trackway → footprint (trace + track). Burrows and trails → fossil.
- rock is only for real rock (status non_fossil).
- "Seed fern" is a plant group name → usually leaf_frond, NOT reproductive_structure.
- "Dicot leaf" / leaf impression → plant + leaf_frond.
- Prefer uncertain + low confidence when image and page disagree or evidence is weak.
- Do not invent a genus; blank taxon is fine.
"""


def build_user_prompt(
    *,
    page_text: str,
    taxon: str,
    suggested_status: str,
    suggested_group: str,
    suggested_morphology: str,
    labels: dict[str, Any] | None = None,
) -> str:
    data = labels or load_labels()
    morph = data.get("morphology") or {}
    return (
        f"Allowed section: {data.get('section')}\n"
        f"Allowed subtype by section: {json.dumps(data.get('subtype') or {})}\n"
        f"Allowed status: {data.get('status')}\n"
        f"Allowed group: {data.get('group')}\n"
        f"Allowed morphology by group: {json.dumps(morph)}\n"
        f"All morphology values: {all_morphology_labels(data)}\n"
        f"Suggested (may be WRONG): status={suggested_status!r}, "
        f"group={suggested_group!r}, morphology={suggested_morphology!r}, taxon={taxon!r}\n\n"
        f"Museum/page text (may be truncated):\n{page_text or '(no page text)'}\n\n"
        "Label the attached specimen image using the rules."
    )


def _extract_json_object(text: str) -> dict[str, Any]:
    raw = (text or "").strip()
    if raw.startswith("```"):
        raw = re.sub(r"^```(?:json)?\s*", "", raw)
        raw = re.sub(r"\s*```$", "", raw)
    try:
        data = json.loads(raw)
        if isinstance(data, dict):
            return data
    except json.JSONDecodeError:
        pass
    match = re.search(r"\{.*\}", raw, flags=re.DOTALL)
    if not match:
        raise ValueError(f"No JSON object in model response: {raw[:200]!r}")
    data = json.loads(match.group(0))
    if not isinstance(data, dict):
        raise ValueError("Model JSON was not an object")
    return data


class GeminiLabeler:
    def __init__(
        self,
        api_key: str,
        *,
        model: str | None = None,
    ) -> None:
        if not api_key:
            raise ValueError("GEMINI_API_KEY is required")
        from google import genai

        self.model_name = model or DEFAULT_MODEL
        self._client = genai.Client(api_key=api_key)

    def label_image(
        self,
        image_path: Path,
        *,
        page_text: str = "",
        taxon: str = "",
        suggested_status: str = "",
        suggested_group: str = "",
        suggested_morphology: str = "",
    ) -> LabelProposal:
        mime = "image/jpeg"
        image_bytes = _load_image_bytes_resized(image_path, max_side=1280)
        prompt = build_user_prompt(
            page_text=page_text,
            taxon=taxon,
            suggested_status=suggested_status,
            suggested_group=suggested_group,
            suggested_morphology=suggested_morphology,
        )

        from google.genai import types
        import time

        last_exc: Exception | None = None
        text = ""
        for attempt in range(5):
            try:
                response = self._client.models.generate_content(
                    model=self.model_name,
                    contents=[
                        types.Content(
                            role="user",
                            parts=[
                                types.Part.from_text(
                                    text=SYSTEM_INSTRUCTIONS + "\n\n" + prompt
                                ),
                                types.Part.from_bytes(data=image_bytes, mime_type=mime),
                            ],
                        )
                    ],
                    config=types.GenerateContentConfig(
                        temperature=0.1,
                        response_mime_type="application/json",
                    ),
                )
                text = getattr(response, "text", None) or ""
                if not text and getattr(response, "candidates", None):
                    try:
                        text = response.candidates[0].content.parts[0].text  # type: ignore[index]
                    except Exception as exc:  # noqa: BLE001
                        raise ValueError(f"Empty Gemini response: {exc}") from exc
                break
            except Exception as exc:  # noqa: BLE001
                last_exc = exc
                msg = str(exc)
                retryable = any(code in msg for code in ("503", "429", "UNAVAILABLE", "high demand"))
                if not retryable or attempt == 4:
                    raise
                time.sleep(min(60.0, 2.0 ** attempt * 2.0))
        else:
            assert last_exc is not None
            raise last_exc

        data = _extract_json_object(text)
        return parse_model_json(data)
