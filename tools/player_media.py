"""Build the independent GUI and two self-contained Wwise banks from pinned local media.

Only the output of derive() can enter the private cache. Neither the provider
prefab, trigger lists, host code nor its original resource names are installed.
"""
import io
from pathlib import Path
import struct
import zipfile

from tools import player_arm as arm, player_shared as shared
from tools.ls120_audio import BANKS, HUD_KEY, HUD_SHA, TRIGGER_KEY, TRIGGER_SHA, dword, parse, sha, u32

CACHE_SHA = "65a4c36ca967161a6052a9500cfa1111713e339d9e4af4a6da6380c739f83180"
CACHE = arm.CACHE.parent / ("media-" + CACHE_SHA[:12] + ".zip")
GUI_KEYS = {
    shared.GUI: (0xAB3E421653708221, "5ad64cbc136579f499a49e8e2a33b6bdfeb80522ff1983f6f54e11e944e444c1"),
    shared.MATERIAL: (0x9B2303B0E3F42901, "394656514ba469ce3de4d7c1e68de621e1b2bfa8a18d1e1e106a9940968894f2"),
    shared.UVS: (0x70B597D3AF92C7C1, "13400578fc7b30d8ea94f9a25d7d5e4aa307ca1f56bdcbbea1f0fe05209cdec0"),
    shared.TEXTURES[0]: (0xBF59A99725B73EED, "3ce9d0860c5f08f575486d028e7ec72c7e0e09ed4f411e93e2aa61df74c67360"),
    shared.TEXTURES[1]: (0x0D442DCCA3AADE0D, "a8dce7378760a733541b7dc8b0d7e431d9437d272d80bd0ac4441e348747eeff"),
    shared.TEXTURES[2]: (0xDC4185A129CB6BAC, "97b5358610cda852f5b81132e37bea435a960eb154f6559fa4f4a00c7fc73cc1"),
    shared.TEXTURES[3]: (0x9A11E071DAC0A2DD, "f6e810d8ee997f7b80d5ec6bbd721ba09877502776ea30cc80201f7900bcb73f"),
}
HUD_TRIGGER = 0x760889D4083DFF01
HUD_TRIGGER_SHA = "d3cb3bb983433b7a9d5b9ae2623d33b7ba840377e93296532d625a71773c3310"
# Trigger, event. The arm events match the existing player. The five HUD
# events use the self-contained 1.20 media instead of retail streaming files.
CUES = {
    "gauntlet": {
        "on_arm": (0x83C38017, 0x9BEB3EBB), "off_arm": (0x3D1A2ECB, 0xFFECDBB4),
        "on_flash": (0x7D430135, 0x19A77CD8), "off_flash": (0x7B59E949, 0xEFC541E0),
        "off_stop": (0x7B59E949, 0x174EC55D), "boost_charge": (0x7542822E, 0xA7C7F47D),
        "boost_pulse": (0x479A7BE1, 0xF4A0010B),
    },
    "hud": {
        "hud_open": (0x3D81C634, 0xC7C18247), "hud_stock": (0x0B8E69D7, 0xDE80560A),
        "hud_active": (0x17AFC723, 0xE34A053D), "hud_warn": (0xA8DB54C3, 0x1EA2C6ED),
        "hud_end": (0x0A1A1395, 0x06F92C8C),
    },
}
# Pinned bank ID, bus ID, states referenced by the bus, local Play actions.
SPECS = {"gauntlet": (0x96EF3C98, 0x4E73AF4F, 7, 28), "hud": (0x29DF573F, 0x48F0B18A, 2, 10)}


def bank_id(stem):
    """Wwise ShortID of the file stem."""
    value = 2166136261
    for octet in stem.lower().encode("ascii"):
        value = (value * 16777619 & 0xffffffff) ^ octet
    return value


def independent_bank(key, data, triggers):
    """Keep every object, event, gain and WEM. Change BKHD and local Play bank IDs only."""
    old, bus_id, states, plays = SPECS[key]
    new = bank_id(shared.BANKS[key])
    prefix, rows = parse(data)
    assert u32(data, 12) == old and old != new
    bus, = (b for kind, b in rows if kind == 8)
    assert u32(bus) == bus_id and sum(b[:4] in bus for kind, b in rows if kind == 1) == states
    events = {u32(b) for kind, b in rows if kind == 4}
    for trigger, event in CUES[key].values():
        assert event in events and triggers.count(struct.pack("<II", trigger, event)) == 1
    result = bytearray(data)
    struct.pack_into("<I", result, 12, new)
    pos, count = len(prefix) + 12, 0
    for kind, body in rows:
        pos += 5 + len(body)
        if kind == 3 and body[4:6] == b"\x03\x04":
            assert len(body) in (22, 32) and u32(body, -8) == old
            struct.pack_into("<I", result, pos-8, new)
            count += 1
    assert pos == len(data) and count == plays and dword(old) not in result
    assert result.count(dword(new)) == plays + 1
    return bytes(result)


def derive(pak):
    if sha(pak) != arm.PAK_SHA:
        raise ValueError("Unexpected 1.20 media source")
    arm_key, arm_digest = BANKS["gauntlet"][:2]
    wanted = dict(GUI_KEYS.values()) | {arm_key: arm_digest, HUD_KEY: HUD_SHA,
                                       TRIGGER_KEY: TRIGGER_SHA, HUD_TRIGGER: HUD_TRIGGER_SHA}
    data = {}
    for key, pos, n, raw, flags, _ in struct.iter_unpack("<6Q", pak[16:16+117*48]):
        if key in wanted:
            assert n == raw and not flags & 15 and key not in data and 0 < pos < pos+n <= len(pak)
            data[key] = pak[pos:pos+n]
            assert sha(data[key]) == wanted[key]
    assert data.keys() == wanted.keys() and GUI_KEYS.keys() == shared.INPUTS.keys()
    files = {shared.target(name): shared.redirect(data[key], shared.LINKS.get(name, ()))
             for name, (key, _) in GUI_KEYS.items()}
    for name, key, triggers in (("gauntlet", arm_key, TRIGGER_KEY), ("hud", HUD_KEY, HUD_TRIGGER)):
        files[shared.BANK_FILES[name]] = independent_bank(name, data[key], data[triggers])
    assert files.keys() == shared.media_names()
    return files


def from_fmm(path):
    files = derive(arm.read_pak(path))
    if sha(arm.cache_bytes(files)) != CACHE_SHA:
        raise ValueError("Unexpected private WB14 media output")
    return files


def cached(path):
    if not path.is_file() or path.stat().st_size > 2_000_000:
        raise ValueError("Missing or invalid WB14 media cache. Use --ascendance or python -B -m tools.player_media <1.20 FMM>")
    data = path.read_bytes()
    if sha(data) != CACHE_SHA:
        raise ValueError("WB14 media SHA-256 mismatch")
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        assert z.namelist() == sorted(shared.media_names())
        return {name: z.read(name) for name in z.namelist()}


def export(original, out):
    data = arm.cache_bytes(from_fmm(original))
    out.parent.mkdir(parents=True, exist_ok=True)
    if not out.exists():
        with out.open("xb") as stream:
            stream.write(data)
    cached(out)


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description="Prepare private WB14 standalone HUD and sound media")
    parser.add_argument("original", type=Path)
    export(parser.parse_args().original, CACHE)
    print("Verified", CACHE)
