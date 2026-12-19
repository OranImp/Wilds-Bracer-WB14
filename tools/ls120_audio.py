"""Build a reversible, local-only 1.20 audio overlay from a verified user FMM.

No game-folder operations, no plugin execution, no HUD bank, no media
re-encoding. Sound properties are handled only for these pinned v145 banks.
"""
from collections import Counter
from hashlib import sha256
import io
import json
from pathlib import Path
import struct
import zipfile

from tools import player_arm as arm

if not __debug__:
    raise RuntimeError("Checks must be enabled")

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist" / "ls120-audio"
STEM = "natives/stm/sound/wwise/ascendancelongsword_"
TRIGGER = "natives/stm/sound/userdata/11_triggerinfolist/hunter/ascendancelongsword_gauntlet_triggerinfolistdata.user.3"
TRIGGER_SHA = "f5b197eabcb8288d2f0fd907ca2af57aa1467012b0398c4222640df70427c34e"
HUD_KEY = 0x9C949C072729EEF5
HUD_SHA = "987f45d3be5143a2e8d2fe11cf654d51395821621dee38b12cb6b6433cc059d2"
TRIGGER_KEY = 0xEF70195F946E91E0
M30_TRIGGER_KEY = 0x51B94A0E43F89896
M30_TRIGGER_SHA = "94a56e898f8088ec8fef9a8137a179d810a09dcc08aad6094611fef9470c593e"
# Iai Spirit Slash: Instant. Trigger -> (event, media in its two layers).
# Identify the original WEMs in the pinned 1.20 bank. Other Iai and dash
# cues stay at the 1.0 mix, even when they use the same container type.
INSTANT = {
    0x45CAD71F: (0x62A6448A, {614758390, 748073881}),
    0x29E79CC8: (0x2C65F89A, {908781310, 137825367}),
}
INSTANT_EXTRA_DB = 1.5
# key, bank byte digest, sound count, event count, requested dB.
BANKS = {
    "m3_delta": (0x2DB20410806492BB, "8bf8e769382b605de368c3a6c971b1ae67715935ecce6df714b1544c2daf322f", 7, 5, 4.0),
    "m30_effect": (0x799C80F0CB171A7B, "27e7f05f3743dc56527ff42e5c75282afb5dc3497082ee5d32168a406046cebf", 16, 15, 3.0),
    "gauntlet": (0x3C0AC993866238D3, "76158d0b0ff51945b3daf366b93a3f914f9f62ab6062b2768383048428d62a6b", 68, 23, 5.0),
}


def sha(data):
    return sha256(data).hexdigest()


def source(path):
    if path.stat().st_size != 43403111:
        raise ValueError("Expected a complete 1.20 FMM archive")
    blob = path.read_bytes()
    if sha(blob) != arm.ORIGINAL:
        raise ValueError("FMM SHA-256 mismatch")
    with zipfile.ZipFile(io.BytesIO(blob)) as z:
        pak = z.read("Ascendance Long Sword/pak_mods/AscendanceLongSword.pak")
    if sha(pak) != arm.PAK_SHA:
        raise ValueError("PAK mismatch")
    wanted = {row[0]: row[1] for row in BANKS.values()} | {
        TRIGGER_KEY: TRIGGER_SHA, HUD_KEY: HUD_SHA, M30_TRIGGER_KEY: M30_TRIGGER_SHA}
    data = {}
    for key, pos, n, raw, flags, _ in struct.iter_unpack("<6Q", pak[16:16+117*48]):
        if key in wanted:
            assert n == raw and not flags & 15 and key not in data
            data[key] = pak[pos:pos+n]
            assert sha(data[key]) == wanted[key]
    assert data.keys() == wanted.keys()
    return data


def u32(data, offset=0):
    return struct.unpack_from("<I", data, offset)[0]


def dword(number):
    return struct.pack("<I", number)


def parse(bank):
    i = 0
    for tag in (b"BKHD", b"DIDX", b"DATA", b"HIRC"):
        assert bank[i:i+4] == tag
        size = u32(bank, i+4)
        if tag == b"BKHD":
            assert u32(bank, i+8) == 145
        if tag == b"DIDX":
            media = {mid: size for mid, off, size in struct.iter_unpack("<III", bank[i+8:i+8+size])}
        if tag == b"HIRC":
            break
        i += 8 + size
    assert i + 8 + size == len(bank)
    count = u32(bank, i+8)
    pos = i + 12
    records = []
    matched = set()
    for _ in range(count):
        kind, size = struct.unpack_from("<BI", bank, pos)
        body = bank[pos+5:pos+5+size]
        assert len(body) == size and size >= 4
        if kind == 2:
            assert media[u32(body, 9)] == u32(body, 13)
            matched.add(u32(body, 9))
        records.append((kind, body))
        pos += 5 + size
    assert pos == len(bank) and matched == media.keys()
    return bank[:i], records


def static_volume(nodes, sound):
    """Read Sound -> local containers once. No assumptions about external buses."""
    key, value, seen = u32(sound), 0.0, set()
    while key in nodes:
        assert key not in seen
        seen.add(key)
        typ, body = nodes[key]
        offset = 32 if typ == 2 else 18
        assert body[offset-14:offset-9] == bytes(5)
        count = body[offset]
        props = body[offset+1:offset+1+count]
        if 0 in props:
            assert props.count(0) == 1
            value += struct.unpack_from("<f", body, offset+1+count+4*props.index(0))[0]
        key = u32(body, offset-5)
    assert -96.0 <= value <= 12.0
    return round(value, 2)


def leaf(body, gain):
    # These Sound objects contain either no static property or an existing
    # loop property. Preserve the entire property tail, including randomness.
    assert body[4:9] == b"\x01\x00\x04\x00\x00" and body[17:27] == bytes(10)
    count = body[32]
    assert (count, len(body)) in ((0, 50), (1, 55))
    if count:
        assert body[33:38] == b"\x3a\0\0\0\0"
    if gain == 0:
        return body
    assert 0 < gain <= 5.0
    return (body[:32] + bytes([count+1, 0]) + body[33:33+count]
            + struct.pack("<f", gain) + body[33+count:])


def gauntlet_ids(records, forbidden):
    # Native and WB14 both register the same 23 event IDs. Separate the
    # overlay graph but keep trigger, bank, switch, state and media IDs.
    types = {u32(b): t for t, b in records if 2 <= t <= 7}
    assert Counter(types.values()) == {2: 68, 3: 32, 4: 23, 5: 46, 6: 23, 7: 4}
    values = []
    for old in sorted(types):
        token = "wb14_local_ls120_arm_" + str(old)
        val = 2166136261
        for ch in token.encode("ascii"):
            val = (val * 16777619 & 0xffffffff) ^ ch
        assert val not in forbidden and val not in values and val not in (0, 0xffffffff)
        values.append(val)
    return dict(zip(sorted(types), sorted(values), strict=True)), types


def private_graph(records, mapping, types):
    # Operate only on verified reference slots. In particular, the Switch
    # children also occur in the state mapping and per-node parameters.
    edges = Counter()
    output = []
    for kind, body in records:
        obj = u32(body)
        if not 2 <= kind <= 7:
            output.append((kind, body))
            continue
        buf = bytearray(body)
        links = {p: u32(body,p) for p in range(4,len(body)-3) if u32(body,p) in mapping}
        assert all(b >= a+4 for a,b in zip(links, list(links)[1:]))
        if kind == 2:
            assert list(links) == [27] and types[links[27]] == 5
        elif kind == 3:
            assert list(links) == [6] and types[links[6]] == 6
        elif kind == 4:
            assert list(links) == list(range(5,5+4*body[4],4)) and all(types[v] == 3 for v in links.values())
        else:
            children = {}
            for pos, target in links.items():
                if pos == 13:
                    assert types[target] in (6, 7)
                    continue
                assert pos >= 40 and types[target] in (2, 5, 6, 7)
                children[target] = children.get(target, 0) + 1
            assert children
            if kind == 5:
                assert set(children.values()) == {2} and all(types[c] == 2 for c in children)
            if kind == 6:
                assert sorted(children.values()) == [3,4] and all(types[c] == 5 for c in children)
        for pos, target in links.items():
            edges[kind,types[target]] += 1
            buf[pos:pos+4] = dword(mapping[target])
        buf[:4] = dword(mapping[obj])
        output.append((kind,bytes(buf)))
    assert edges == {(6,5):161, (5,2):136, (2,5):68, (5,6):46, (3,6):32,
                     (4,3):32, (6,7):23, (7,6):23, (7,7):6}
    return output


def triggers(blob, mapping, types):
    assert sha(blob) == TRIGGER_SHA
    out = bytearray(blob)
    offsets = [432, *range(532,2453,96)]
    events = set()
    for offset in offsets:
        key = u32(blob, offset)
        assert types[key] == 4 and key not in events
        events.add(key)
        out[offset:offset+4] = dword(mapping[key])
    # One bank event is not registered in this trigger list. Do not invent
    # another entry for it. All existing game-side trigger IDs stay intact.
    assert {k for k,t in types.items() if t == 4} - events == {0x31cf395b}
    return bytes(out)


def instant_voices(records, trigger_list):
    """Require a dedicated trigger -> event -> play -> blend -> pair of sounds."""
    events = {u32(b): b for t,b in records if t == 4}
    actions = {u32(b): b for t,b in records if t == 3}
    blends = {u32(b) for t,b in records if t == 9}
    targets = {}
    for trigger, (event, expected) in INSTANT.items():
        assert trigger_list.count(dword(trigger) + dword(event)) == 1
        ev = events[event]
        assert len(ev) == 9 and ev[4] == 1
        action = u32(ev, 5)
        play = actions[action]
        assert play[4:6] == b"\x03\x04"
        blend = u32(play, 6)
        assert blend in blends
        parents = {u32(b) for t,b in records if t == 5 and u32(b, 13) == blend}
        leaves = {u32(b): u32(b, 9) for t,b in records if t == 2 and u32(b, 27) in parents}
        assert len(parents) == len(leaves) == 2 and set(leaves.values()) == expected
        # A second route into any of these nodes would affect other moves.
        assert {i for i,b in events.items() if dword(action) in b[5:]} == {event}
        branch = {blend} | parents | leaves.keys()
        assert {i for i,b in actions.items() if u32(b, 6) in branch} == {action}
        for voice, media in leaves.items():
            assert voice not in targets
            targets[voice] = dict(trigger=trigger, event=event, media=media)
    return targets


def generate(original, *, instant=False):
    data = source(original)
    m30_triggers = data.pop(M30_TRIGGER_KEY)
    forbidden = {u32(b) for key,bank in data.items() if key != TRIGGER_KEY for _,b in parse(bank)[1]}
    out, stats = {}, {}
    for name,(key, expected, voices, events, amount) in BANKS.items():
        prefix, records = parse(data[key])
        nodes = {u32(b):(t,b) for t,b in records if t in (2,5,6,7,9)}
        assert len(nodes) == sum(t in (2,5,6,7,9) for t,b in records)
        assert sum(t == 4 for t,b in records) == events
        targets = instant_voices(records, m30_triggers) if instant and name == "m30_effect" else {}
        updated, changes = [], []
        for t,b in records:
            if t == 2:
                level = static_volume(nodes, b)
                # This ceiling applies to the authored local static gain,
                # not to the final in-game mix or the decoded sample peak.
                base = round(max(0.0, min(amount, 2.0-level)), 2)
                gain = base
                detail = {}
                if u32(b) in targets:
                    gain = round(max(0.0, min(amount + INSTANT_EXTRA_DB, 2.0-level)), 2)
                    detail = dict(instant=targets[u32(b)], extra_db=round(gain-base, 2))
                changes.append(dict(id=u32(b), input_db=level, add_db=gain, **detail))
                b = leaf(b, gain)
            updated.append((t,b))
        assert len(changes) == voices
        record = dict(source=expected, events=events, voices=voices, target_db=amount, changes=changes)
        if name == "gauntlet":
            mapping, types = gauntlet_ids(records, forbidden)
            updated = private_graph(updated, mapping, types)
            out[TRIGGER] = triggers(data[TRIGGER_KEY], mapping, types)
            record["event_ids"] = {i:j for i,j in mapping.items() if types[i] == 4}
        objects = dword(len(updated)) + b"".join(bytes([kind])+dword(len(body))+body for kind,body in updated)
        result = prefix + b"HIRC" + dword(len(objects)) + objects
        assert parse(result) == (prefix, updated)
        out[STEM+name+".sbnk.1.x64"] = result
        stats[name] = record
    assert len(out) == 4 and not any("hud" in n.lower() for n in out)
    return out, stats


def build(original, root=OUT, *, instant=False):
    assets, stats = generate(original, instant=instant)
    data = arm.cache_bytes(assets)
    digest = sha(data)
    version = "1.1" if instant else "1.0"
    label = f"WB14-LS120-Audio-{version}-local.zip"
    manifest = dict(input_fmm=arm.ORIGINAL, package=label, sha256=digest, banks=stats,
                    hud_original=HUD_SHA, files={k:sha(v) for k,v in assets.items()})
    if instant:
        manifest["instant"] = dict(extra_db=INSTANT_EXTRA_DB, trigger_sha256=M30_TRIGGER_SHA)
    dest = root / digest[:12]
    dest.mkdir(exist_ok=True,parents=True)
    for name,blob in [(label,data), ("manifest.json", (json.dumps(manifest,indent=2)+"\n").encode())]:
        path = dest/name
        if not path.exists():
            with path.open("xb") as f:
                f.write(blob)
        if path.read_bytes() != blob:
            raise FileExistsError(path)
    return dest


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description="Build the local-only Long Sword 1.20 move and gauntlet audio overlay")
    parser.add_argument("original", type=Path)
    parser.add_argument("--instant", action="store_true", help="Build 1.1 with a small increase for Iai Spirit Slash: Instant")
    args = parser.parse_args()
    print(build(args.original, instant=args.instant))
