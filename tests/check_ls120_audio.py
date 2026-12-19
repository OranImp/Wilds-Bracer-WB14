"""Independently undo the audio edits and compare all original source bytes."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import struct
import sys
import tempfile
import zipfile

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from tools import ls120_audio as sound

# Media IDs and expected gain in the 1.20 M30 bank. Compare against the exact
# mix heard in the hotfix.6 session, independently of the generator's targets.
LIVE_MIX_SHA = "0c96d96e53168c9e4fc37bf13edb99e68d2babf35f73f6c787d435441205e907"
INSTANT_GAIN = {614758390: 4.5, 748073881: 2.0, 908781310: 4.5, 137825367: 4.5}


def check_instant(fmm, current, meta, ref):
    previous, _ = sound.generate(fmm)
    assert sound.sha(sound.arm.cache_bytes(previous)) == LIVE_MIX_SHA
    path = sound.STEM + "m30_effect.sbnk.1.x64"
    assert previous.keys() == current.keys()
    assert {k for k in current if previous[k] != current[k]} == {path}
    head, before = sound.parse(previous[path])
    prefix, after = sound.parse(current[path])
    assert head == prefix
    seen = set()
    details = {c["id"]: c for c in meta["banks"]["m30_effect"]["changes"] if "instant" in c}
    assert len(details) == 4 and meta["instant"]["extra_db"] == 1.5
    for (kind, old), (t, new) in zip(before, after, strict=True):
        assert kind == t
        if t != 2 or sound.u32(old, 9) not in INSTANT_GAIN:
            assert old == new
            continue
        media = sound.u32(old, 9)
        assert media not in seen
        seen.add(media)
        detail = details[sound.u32(old)]
        assert detail["instant"]["media"] == media
        assert old[32:34] == b"\x01\x00"
        base, = struct.unpack_from("<f", old, 34)
        db = INSTANT_GAIN[media]
        assert base == (2.0 if media == 748073881 else 3.0)
        assert new == old[:34] + struct.pack("<f", db) + old[38:]
        assert detail["extra_db"] == db - base and detail["add_db"] == db
        assert detail["input_db"] + db <= 2.0
    assert seen == INSTANT_GAIN.keys()
    print("PASS Instant vs tested 1.0: three +1.5 dB, one capped, all other voices and assets identical")
    # Simulate a missing registration and a separate move sharing the same
    # play action. Both must stop the build before any gain can be applied.
    triggers = ref[sound.M30_TRIGGER_KEY]
    original = sound.parse(ref[sound.BANKS["m30_effect"][0]])[1]
    cue, = (b for t,b in original if t == 4 and sound.u32(b) == 0x62A6448A)
    shared = original + [(4, sound.dword(42) + cue[4:])]
    for rows, table in ((original, b""), (shared, triggers)):
        try:
            sound.instant_voices(rows, table)
        except AssertionError:
            continue
        raise AssertionError("Unsafe Instant route accepted")
    print("PASS missing trigger and shared play action rejected")


def ids(rows):
    names = [sound.u32(b) for t,b in rows if 2 <= t <= 7]
    assert len(names) == len(set(names))
    return set(names)


def player_nodes(buf):
    # Player banks can contain both streamed and resident voices. The only
    # cross-bank constraint here is the identity of the objects in HIRC.
    pos = 0
    result = None
    while pos < len(buf):
        tag, size = struct.unpack_from("<4sI", buf, pos)
        end = pos + 8 + size
        assert end <= len(buf)
        if tag == b"HIRC":
            assert result is None
            n = sound.u32(buf, pos+8)
            offset = pos + 12
            objects = []
            for _ in range(n):
                kind, length = struct.unpack_from("<BI", buf, offset)
                assert length >= 4 and offset+5+length <= end
                objects.append((kind, buf[offset+5:offset+5+length]))
                offset += 5 + length
            assert offset == end
            result = ids(objects)
        pos = end
    assert result is not None
    return result


def restore_links(blob, backward):
    # Invert every mapped reference, not just the declared offsets of the writer.
    out = bytearray(blob)
    refs = 0
    for i in range(len(blob)-3):
        key = sound.u32(blob, i)
        if key in backward:
            out[i:i+4] = struct.pack("<I",backward[key])
            refs += 1
    return bytes(out), refs


def verify(folder, fmm, player):
    ref = sound.source(fmm)
    meta = json.loads((folder/"manifest.json").read_bytes())
    assert meta["input_fmm"] == sound.arm.ORIGINAL
    archive = folder/meta["package"]
    assert sha256(archive.read_bytes()).hexdigest() == meta["sha256"]
    assert folder.name == meta["sha256"][:12]
    with zipfile.ZipFile(archive) as z:
        assert z.namelist() == sorted(meta["files"]) and len(z.namelist()) == 4
        new = {n:z.read(n) for n in z.namelist()}
        assert not any("hud" in k.lower() or "gui" in k.lower() for k in new)
    assert {k: sound.sha(v) for k,v in new.items()} == meta["files"]
    instant = "instant" in meta
    if instant:
        assert meta["package"] == "WB14-LS120-Audio-1.1-local.zip"
        check_instant(fmm, new, meta, ref)
    else:
        assert meta["sha256"] == LIVE_MIX_SHA
    assert sound.HUD_SHA == meta["hud_original"] == sound.sha(ref[sound.HUD_KEY])
    assert sound.HUD_SHA not in meta["files"].values()
    player_meta = json.loads((player/"manifest.json").read_bytes())
    standalone, = player_meta["packages"]
    assert sound.sha((player/standalone).read_bytes()) == player_meta["packages"][standalone]
    with zipfile.ZipFile(player/standalone) as z:
        assert {n.lower() for n in z.namelist()}.isdisjoint(new)
        wb = z.read("natives/stm/sound/wwise/wb14_gauntlet.sbnk.1.x64")
        other = set()
        for name in z.namelist():
            if name.endswith(".sbnk.1.x64"):
                other |= player_nodes(z.read(name))
    total, boosted = 0, 0
    used = set(other)
    for name, (key, digest, count, events, requested) in sound.BANKS.items():
        original = ref[key]
        out = new[sound.STEM+name+".sbnk.1.x64"]
        head, old = sound.parse(original)
        new_head, rows = sound.parse(out)
        assert head == new_head and len(rows) == len(old)
        assert sum(t == 4 for t,b in rows) == events
        assert ids(rows).isdisjoint(used)
        used.update(ids(rows))
        remap = {}
        if name == "gauntlet":
            assert len(ids(old) & other) == 196 and not (ids(rows) & other)
            for (kind, before), (ty, after) in zip(old, rows, strict=True):
                assert kind == ty
                if 2 <= kind <= 7:
                    remap[sound.u32(after)] = sound.u32(before)
            assert len(remap) == 196 and not set(remap).intersection(remap.values())
            trg, occurrences = restore_links(new[sound.TRIGGER],remap)
            assert occurrences == 22 and trg == ref[sound.TRIGGER_KEY]
            orig_ids = {sound.u32(b) for t,b in old if t == 4}
            assert all(sound.dword(i) in wb for i in orig_ids)
            event_ids = {sound.u32(b) for t,b in rows if t == 4}
            assert not orig_ids & event_ids and len(event_ids) == 23
            for pos in (432, *range(532,2453,96)):
                assert sound.u32(new[sound.TRIGGER],pos) in event_ids
                assert sound.u32(new[sound.TRIGGER],pos-4) == sound.u32(trg,pos-4)
        else:
            assert ids(old) == ids(rows)
        tally = Counter()
        for (kind, before), (ty, after) in zip(old,rows,strict=True):
            assert ty == kind
            if remap:
                after, _ = restore_links(after,remap)
            if kind != 2:
                assert before == after
                continue
            total += 1
            change = len(after) - len(before)
            assert change in (0,5)
            db = 0
            if change:
                boosted += 1
                assert after[:32] == before[:32] and after[32] == 1 + before[32]
                count_props = after[32]
                assert after[33] == 0
                pos = 33 + count_props
                db = struct.unpack_from("<f",after,pos)[0]
                if instant and name == "m30_effect" and sound.u32(before,9) in INSTANT_GAIN:
                    assert db == INSTANT_GAIN[sound.u32(before,9)]
                else:
                    assert 0 < db <= requested
                assert after[34:pos] == before[33:pos-1]
                after = after[:32] + bytes([count_props-1]) + after[34:pos] + after[pos+4:]
            tally[db] += 1
            assert before == after
        assert sum(tally.values()) == count
        print("PASS",name,dict(sorted(tally.items())), "event and media checks",events)
    assert (boosted,total) == (89,91)
    print("PASS 89/91 layers raised, full byte reversal, 196 distinct arm node IDs, 22 trigger references, HUD and media untouched")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        rebuilt = sound.build(fmm,root,instant=instant)
        assert all((rebuilt/f.name).read_bytes() == f.read_bytes() for f in (archive,folder/"manifest.json"))
        bad = root/"bad.zip"
        bad.write_bytes(b"invalid")
        try:
            sound.build(bad,root,instant=instant)
        except ValueError:
            pass
        else:
            raise AssertionError("Wrong input accepted")
        print("PASS reproducible build and wrong input rejected")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--ascendance",type=Path,required=True)
    ap.add_argument("--audio",type=Path,required=True)
    ap.add_argument("--player",type=Path,required=True)
    args = ap.parse_args()
    verify(args.audio,args.ascendance,args.player)
