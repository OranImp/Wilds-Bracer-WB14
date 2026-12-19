"""Build a private, model-only it5104 set from the locally supplied 1.20 input.

The player never opens an FMM or PAK.  A separate, pinned local art cache can
be used for subsequent offline builds without the optional Long Sword mod.
"""
import hashlib
import io
from pathlib import Path
import struct
import zipfile

if not __debug__:
    raise RuntimeError("The WB14 arm converter needs Python checks enabled")

ORIGINAL = "724b1a5ebf1cf8c2693ce9714f461f51f260a990374fd816a2435514ffd277f9"
PAK_SHA = "e4aaaeebdd7b53ce81a0c346453d5a6d1ef1c754db01528c3820b2d25ae7a22a"
CACHE_SHA = "31c3ed1d9d138fd9939d04a68d1680b00febba654797beaf1250c7300e84ea2c"
CACHE = Path(__file__).resolve().parents[1] / "dist" / "l0-arm" / ("model-" + CACHE_SHA[:12] + ".zip")

STM = "natives/stm/"
URI = "w14/model/equip/_prefab/arm120/Gauntlet.pfb"
PREFAB = STM + URI.lower() + ".18"
MODEL = "Art/Model/Item/it51/04/0000/"
STEM = MODEL + "it5104_0000_0"
TEX = MODEL + "textures/it5104_0000_0_"
BANK = "Motion/Gimmick/ItemModel/it5104_0000/it5104_0000.motbank"
LIST = BANK.removesuffix(".motbank") + "_0/it5104_0000_0.motlist"
TYPES = ("ALBD", "ATOS", "detail_MSK4", "FL_MSK3", "NRRO", "VE_MSK3")
# The fixed archive contains uncompressed pairs of path IDs.  Limit the
# selection to exactly this gear, including its separate streaming payloads.
KEYS = {
    "mesh": 0x2C02F17A695C9918, "stream": 0x18E89EF09933CC2D,
    "mdf2": 0x2CE92E7F484BFAC2, "jcns": 0x23D3EC7F0CEE9DAB,
    "bank": 0x70CE79F35167C729, "list": 0xA1D538AB33F9A34A,
    "pfb": 0x816CE2E7B5F4D68C,
}
TEXTURE_KEYS = (
    (0x2FF5F0A29DBE1276, 0x9461332A2F3C2967),
    (0xA5F3B2987F524EEB, 0x3D7E0F5A4DA9777E),
    (0x51C1EB4E1892AFAA, 0x1291F57C206E18B3),
    (0xB1A73239DFD5539F, 0x2CE2A3DC3E906E45),
    (0x55FA28F96A8C9B6B, 0x80F2EA127D392FAA),
    (0x607A5CD3EAD2BD68, 0xD1FCA6B6754811DA),
)


def private(uri):
    for old, new in (("Art/", "w14/"), ("Motion/", "w14/mb/")):
        if uri.startswith(old):
            return new + uri[len(old):]
    raise ValueError("Unknown bracer resource")


def layout():
    def file(uri, version, streaming=False):
        return STM + ("streaming/" if streaming else "") + private(uri).lower() + "." + version

    files = {
        PREFAB: KEYS["pfb"],
        file(STEM + ".mesh", "241111606"): KEYS["mesh"],
        file(STEM + ".mesh", "241111606", True): KEYS["stream"],
        file(STEM + ".mdf2", "45"): KEYS["mdf2"],
        file(STEM + ".jcns", "102"): KEYS["jcns"],
        file(BANK, "4"): KEYS["bank"],
        file(LIST, "992"): KEYS["list"],
    }
    for name, (small, large) in zip(TYPES, TEXTURE_KEYS, strict=True):
        uri = TEX + name + ".tex"
        files[file(uri, "241106027")] = small
        files[file(uri, "241106027", True)] = large
    return files


def wide(s):
    return (s + "\0").encode("utf-16le")


def redirect(blob, uri, count=1):
    a, b = wide(uri), wide(private(uri))
    if len(a) != len(b) or blob.count(a) != count or b in blob:
        raise ValueError("Unexpected model reference " + uri)
    return blob.replace(a, b)


def prefab(src):
    """Keep components 1..13. Remove the effect prefab and its manager together.

    Rebuild the PFB.18 resource table and RSZ object/instance offsets. No
    particle provider, original EPV, hunter script or ability is instantiated.
    """
    if hashlib.sha256(src).hexdigest() != "1b3cb12d31087763d1785b4f075ed83f1c4bcfaf2259847acbf05d9aa5660e7a":
        raise ValueError("Unexpected 1.20 gear prefab")
    refs = (STEM + ".mesh", STEM + ".mdf2", BANK, STEM + ".jcns")
    assert struct.unpack_from("<4s5I4Q3i", src) == (b"PFB\0", 1, 5, 0, 0, 0, 68, 80, 120, 630, 0, -1, 10)
    assert struct.unpack_from("<4s5I3Q", src, 630) == (b"RSZ\0", 16, 11, 16, 0, 0, 92, 234, 220)
    ids = struct.unpack_from("<11I", src, 678)
    assert ids == (1, 2, 3, 4, 5, 6, 7, 9, 11, 13, 15)
    table = src[722:722+14*8]
    assert struct.unpack_from("<4I", src, 722+14*8) == (0xF53C28F9, 0xA0E05E19, 0x2609FE06, 0xF9681B0D)
    # JointConstraints ends with a one-element layer list (instance 12).
    # The next byte begins the removed via.Prefab. No retained ID changes.
    payload = src[864:864+1524]
    assert struct.unpack_from("<4I", payload, 1508) == (0, 1, 1, 12)
    names = bytearray()
    offsets = []
    for uri in refs:
        payload = redirect(payload, uri)
        offsets.append(112 + len(names))
        names.extend(wide(private(uri)))
    assert b"V\x00F\x00X\x00/" not in payload
    rsz = 112 + len(names)
    header = struct.pack("<4s5I4Q3i12x4Q", b"PFB\0", 1, 4, 0, 0, 0, 68, 80, 112, rsz, 0, -1, 9, *offsets)
    end = 88 + len(table)
    data = end + (-(rsz + end) % 16)
    objects = struct.pack("<4s5I3Q10I", b"RSZ\0", 16, 10, 14, 0, 0, 88, data, end, *ids[:-1])
    return header + names + (objects + table).ljust(data, b"\0") + payload


def derive(pak):
    if hashlib.sha256(pak).hexdigest() != PAK_SHA:
        raise ValueError("Unexpected arm source archive")
    assert struct.unpack_from("<4sII", pak) == (b"KPKA", 4, 117)
    wanted = layout()
    names = {v: k for k, v in wanted.items()}
    assert len(names) == len(wanted) == 19
    files = {}
    for key, pos, size, raw, flags, _ in struct.iter_unpack("<6Q", pak[16:16+117*48]):
        if key not in names:
            continue
        assert size == raw and not flags & 15 and 0 < pos < pos+size <= len(pak)
        data = pak[pos:pos+size]
        if key == KEYS["pfb"]:
            data = prefab(data)
        elif key == KEYS["mdf2"]:
            for suffix in TYPES:
                data = redirect(data, TEX + suffix + ".tex", 2 if suffix in ("ALBD", "ATOS", "detail_MSK4", "NRRO") else 1)
        elif key == KEYS["bank"]:
            data = redirect(data, LIST)
        name = names[key]
        assert name not in files
        files[name] = data
    assert files.keys() == wanted.keys()
    return files


def read_pak(path):
    if path.stat().st_size != 43403111:
        raise ValueError("Expected the original 1.20 FMM as a local asset source")
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != ORIGINAL:
        raise ValueError("Arm source FMM SHA-256 mismatch")
    with zipfile.ZipFile(io.BytesIO(data)) as source:
        return source.read("Ascendance Long Sword/pak_mods/AscendanceLongSword.pak")


def from_fmm(path):
    return derive(read_pak(path))


def cache_bytes(files):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name)
            info.create_system = 0
            z.writestr(info, data)
    return buf.getvalue()


def cached(path):
    if not path.is_file():
        raise ValueError("Missing WB14 model cache. Use --ascendance <1.20 FMM> or first run python -B -m tools.player_arm <1.20 FMM>")
    if path.stat().st_size > 7_000_000:
        raise ValueError("Unexpected WB14 model archive")
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != CACHE_SHA:
        raise ValueError("WB14 model SHA-256 mismatch")
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        assert z.namelist() == sorted(layout())
        return {name: z.read(name) for name in layout()}


def export(original, out):
    data = cache_bytes(from_fmm(original))
    if hashlib.sha256(data).hexdigest() != CACHE_SHA:
        raise ValueError("Unexpected WB14 model output")
    out.parent.mkdir(parents=True, exist_ok=True)
    if not out.exists():
        with out.open("xb") as stream:
            stream.write(data)
    cached(out)


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description="Prepare the local WB14 arm model for offline builds")
    parser.add_argument("original", type=Path)
    export(parser.parse_args().original, CACHE)
    print("Verified", CACHE)
