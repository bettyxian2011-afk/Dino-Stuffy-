"""Path normalization helpers for portable manifests."""

from __future__ import annotations

from pathlib import Path

PACKAGE_ROOT = Path(__file__).resolve().parents[2]


def to_repo_relative(path: str | Path, root: Path | None = None) -> str:
    """Store paths relative to fossilai/ when possible."""
    base = (root or PACKAGE_ROOT).resolve()
    p = Path(path)
    if not str(path):
        return ""
    try:
        resolved = p.resolve() if p.exists() else (base / p).resolve()
    except OSError:
        resolved = p
    try:
        return str(resolved.relative_to(base)).replace("\\", "/")
    except ValueError:
        return str(p).replace("\\", "/")


def resolve_repo_path(path: str | Path, root: Path | None = None) -> Path:
    """Resolve a manifest path against fossilai/ (handles absolute + relative)."""
    base = (root or PACKAGE_ROOT).resolve()
    p = Path(path)
    if not str(path):
        return base
    if p.is_absolute():
        return p
    return (base / p).resolve()
