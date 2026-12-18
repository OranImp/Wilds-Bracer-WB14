"""Build the player font from the final Lua text, including hosted weapon pages."""
from functools import lru_cache
import hashlib
import io
import os
from pathlib import Path


FONT = "reframework/fonts/WB14UI-v1.ttf"
BASE_SHA = "4c0d426bd0b701e3b5a22ccb7e5357ac1ea27971b27bf328191db9bb09cf7e1d"
SOURCE_SHA = "763146584cf0710223441356b4395e279021b0806c196614377a7a0174ae074a"
SOURCE = Path(r"C:\Windows\Fonts\NotoSansSC-VF.ttf")


def glyphs(text):
    """Safe in a quoted Lua literal. ASCII is always requested separately."""
    chars = sorted({ch for ch in text if ord(ch) >= 128})
    if chars and ord(chars[-1]) >= 0xffff:
        raise ValueError("ImGui player font requires printable BMP text")
    return "".join(chars)


def build(base, scripts):
    if hashlib.sha256(base).hexdigest() != BASE_SHA:
        raise ValueError("Unexpected WB14 UI donor font")
    path = Path(os.environ.get("WB14_UI_FONT_SOURCE") or SOURCE)
    if not path.is_file():
        raise ValueError("Set WB14_UI_FONT_SOURCE to the pinned NotoSansSC-VF.ttf")
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != SOURCE_SHA:
        raise ValueError("NotoSansSC-VF.ttf SHA-256 mismatch")
    return _subset(base, data, glyphs("".join(blob.decode() for blob in scripts.values())))


@lru_cache(maxsize=1)
def _subset(base, data, text):
    # Lazy imports keep the scripts-only and SDK checks independent of fontTools.
    try:
        from fontTools import subset
        from fontTools.ttLib import TTFont
        from fontTools.varLib.instancer import instantiateVariableFont
    except ImportError as exc:
        raise ValueError("Player archives require fonttools==4.63.0") from exc
    with TTFont(io.BytesIO(base)) as previous:
        wanted = set(previous.getBestCmap()) | set(range(32, 127)) | set(map(ord, text))
    font = TTFont(io.BytesIO(data), recalcTimestamp=False)
    missing = wanted.difference(font.getBestCmap())
    if missing:
        raise ValueError(f"UI source missing codepoints {sorted(missing)}")
    # Subset before instancing to avoid processing the entire CJK variable font.
    sub = subset.Subsetter(options=subset.Options(
        layout_features=["kern", "liga", "ccmp", "locl"],
        name_IDs=[0, 1, 2, 3, 4, 5, 6, 13, 14],
    ))
    sub.populate(unicodes=wanted)
    sub.subset(font)
    instantiateVariableFont(font, {"wght": 450}, inplace=True)
    font.recalcTimestamp = False
    out = io.BytesIO()
    font.save(out)
    with TTFont(out) as check:
        assert "fvar" not in check and wanted.issubset(check.getBestCmap())
    return out.getvalue()
