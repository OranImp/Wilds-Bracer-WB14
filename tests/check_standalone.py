"""Offline checks for the player which has no Ascendance runtime dependency."""
import argparse
import hashlib
import io
import json
import re
from pathlib import Path
import struct
import tempfile
import tomllib
import zipfile
from unittest.mock import patch

import check_player as h
from tools import player_arm as gear_source
from tools import build_player as p, player_shared as shared, player_sparks, player_media, ls120_audio

SDK = h.read("standalone_sdk")
BOOT = h.BOOT.replace("not mod.weapons[3].engine",
                      "not mod.weapons[3] and not mod.stats.weapon_host.engines.wp03")
assert BOOT != h.BOOT
ONE_PRESS = ("tap_ready tap_idle tap_stop tap_moving tap_dash tap_axe tap_sample tap_poll_only "
             "tap_dash_damage tap_dash_late_damage tap_dash_axe_late_damage "
             "tap_dash_move tap_dash_axe tap_dash_axe_interrupt tap_dash_axe_refused "
             "tap_interrupted tap_refused wrong_motion retry_run retry_dodge retry_refused retry_timeout").split()
CONTEXT = ("key_hit key_self key_field key_base key_base_hit key_base_ctx key_small key_small_weak key_small_change key_ignored key_swapped key_mini key_enum key_wrong_enum key_failed "
           "ctx_direct ctx_holder ctx_next ctx_declined via_large via_small via_direct via_absent via_foreign "
           "via_switched via_bad_holder via_bad_context via_error via_retarget via_tag_only").split()
MODES = ("missing refused inactive natural timed split_window focus_window limit capped_limit full duplicate regrow_offscreen timeout ending hud hit weak small sensor other_hit "
         "animal shell bad_damage sensor_contact contact_swap invalid_then_valid no_category missing_holder missing_basic wrong_basic reflect_error stale_target bad_attack "
         "foreign no_key no_context tent pause healed wrong_index disabled no_master failed_read other_provider "
         "unchanged late_pause retired swap roundtrip serial lost_owner denied").split()
CB = "checkpoint old_checkpoint bad_count big_duration unready session quest mixed clash_fourth".split()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def reference(path):
    """Observe numeric settings in an optional, original 1.20 archive in memory only."""
    protected = p.original_files(path)
    with zipfile.ZipFile(path) as z:
        def read(suffix):
            name, = (name for name in z.namelist() if name.endswith("/" + suffix))
            return z.read(name)

        types = {v["name"]: v["fields"] for v in tomllib.loads(read("AscendanceLongSword.toml").decode("utf-8-sig"))["types"]
                 if "fields" in v}
        pak = read("AscendanceLongSword.pak")

    assert struct.unpack_from("<4sII", pak) == (b"KPKA", 4, 117)
    assert {"_TrainingBoostMode", "_TrainingBoostModeOld", "_GauntletObject", "_GauntletSlinger"} <= {
        i["name"] for i in types["app.AscendanceLongSword.cHunterBoostAbility"]}
    assert types["app.TrainingAreaSettingsGUIContext"][0]["name"] == "_AscendanceBoostTrainingMode"
    # Original 1.20 EPV. For both 001 and 020 the serialized ColorB
    # parameter is solid blue, not the white default on a bare element.
    off, = (off for lo, hi, off, n, raw, flags, _ in struct.iter_unpack("<IIQQQQQ", pak[16:16+117*48])
            if (lo, hi) == (3944914979, 1738533523) and n == raw == 5781 and not flags & 15)
    epv = pak[off:off+5781]
    assert sha(epv) == "eb746d29c4b278feb8078842064413dfe38f5b5cf9c2a52266bddd7779b5a82f"
    spark, = (pak[at:at+n] for lo, hi, at, n, raw, flags, _ in struct.iter_unpack("<IIQQQQQ", pak[16:16+117*48])
              if (lo, hi) == (3413905942, 1217205289) and n == raw == 23874 and not flags & 15)
    assert sha(spark) == player_sparks.SOURCE_SHA
    for pos in (1720, 2352, 4288):
        assert epv[pos:pos+12] == "ColorB".encode("utf-16le")
        assert struct.unpack_from("<I", epv, pos+36) == (0xFFFF0000,)
    print("PASS 1.20 original 000 spark source, 000/001/020 EPV ColorB")

    def settings(size, digest):
        data, = (pak[off:off+n] for _, _, off, n, raw, flags, _ in struct.iter_unpack("<IIQQQQQ", pak[16:16+117*48])
                 if n == raw == size and not flags & 15)
        assert sha(data) == digest
        r = struct.unpack_from("<Q", data, 32)[0]
        assert data[r:r+4] == b"RSZ\0"
        return data[r+struct.unpack_from("<Q", data, r+32)[0]:]

    raw = settings(532, "a27fb46304254f88f12f026578331a3ff296f4478cd90f2a307541eaf1884c6a")
    fields = types["app.user_data.AscendanceBoostParam"]
    assert fields[0]["type"] == "app.user_data.AscendanceGaugeLevel[]"
    start = 8 * len(types[fields[0]["type"][:-2]]) * 4
    assert struct.unpack_from("<9I", raw, start) == (8, 1, 2, 3, 4, 5, 6, 7, 8)
    fmt = "<" + "".join({"System.Int32": "i", "System.Single": "f"}[v["type"]] for v in fields[1:])
    values = {f["name"]: round(v, 5) for f, v in zip(fields[1:], struct.unpack(fmt, raw[start+36:]), strict=True)}
    expected = dict(_ConsumptionAmount=200, _BoostTime=24, _ScarBreakAmount=50, _ScarBreakTimerAmount=10,
                    _OtherPlayerAddGaugeRange=60, _OtherPlayerScarBreakAmount=25, _OtherPlayerScarBreakTimerAmount=10,
                    _TimerIncreaseCountMax=3, _GuardBlockTimerAmount=4, _GuardBlockAmount=20,
                    _BaseDamageRate=.5, _WeakHitDamageRate_Parts=1, _WeakHitDamageRate_Scar=1,
                    _BossEnemyGaugeRate=1, _ZakoEnemyGaugeRate=.1, _BoostingDamageRate=.2,
                    _Wp03GaugeRateByAttack=.5, _GaugeAutoIncreaseValue=1, _GaugeAutoIncreaseCombatValue=4)
    assert expected.items() <= values.items()
    rows = settings(4556, "c417b5c7d7f90bb5d955ba7e38386705658e7e2b8b18f626b9312c6eb8547090")
    rates = [round(r[1], 6) for r in struct.iter_unpack("<iffi?3x", rows[:138*20])]
    assert rates == [.1]*138
    pos = 138*20
    for count in (110, 24, 4):
        assert struct.unpack_from("<I", rows, pos)[0] == count
        pos += 4+4*count
    assert pos == len(rows)
    print("PASS original 1.20 only, 36 protected files, 19 settings and 138 attack coefficients")
    return protected


def check_sparks(files):
    """Parse the packed resources independently. Never accept a mixed node tree."""
    expected = {"000": (b"P_spark1", b"P_spark2", b"P_spark3", b"P_spark4"),
                "001": (b"P_spark1", b"P_spark2"), "020": (b"P_spark_IMP",)}
    keys = {b"Root": 0xfdb0c0b3, b"P_spark1": 0x270a5f41,
            b"P_spark2": 0x1e1b8919, b"P_spark3": 0xdbe6abef, b"P_spark4": 0x0fabc1a1, b"P_spark_IMP": 0xb602b884}
    names = {path for path in files if path.startswith("natives/stm/w14/") and ".efx." in path}
    assert names == set(shared.SPARK_FILES.values()) and set(shared.SPARK_FILES) == set(expected)
    for ident, particles in expected.items():
        data = files[shared.SPARK_FILES[ident]]
        assert data.count(b"efxr") == 1
        count, size = struct.unpack_from("<II", data, 8)
        assert data[:8] == b"efxr\x01\0\0\0" and count == len(particles)+1
        assert struct.unpack_from("<8I", data, 16) == (0, 0, 2, 0, 0, 4 if ident=="000" else 0, len(particles), 0)
        start = 48 + size
        mounted = ident == "000"
        if mounted:
            for i in range(4):
                label = "parts_0%d_HJ_VFX\0" % (i+1)
                assert data[90+i*48:138+i*48] == label.encode() + label.encode("utf-16le")
        assert data[282 if mounted else 90:start].split(b"\0") == [b"Root", *particles, b""]
        for i, word in enumerate(("ColorA", "ColorB")):
            assert data[48+21*i:69+21*i] == (word+"\0").encode() + (word+"\0").encode("utf-16le")
            assert data[start+24*i+12:start+24*i+16] == b"\0\0\xff\xff"
        if mounted:
            assert struct.unpack_from("<4Q", data, start+48) == (0xd91c40e5,0xb560c487,0x599314d1,0xc20c0496)
            start += 32
        end = start + 48 + len(particles)*2
        assert data[start+48:end] == (struct.pack("<4H",0,1,2,3) if mounted else b"\xff\xff"*len(particles))
        for name in (b"Root", *particles):
            _, key, depth, components = struct.unpack_from("<4I", data, end)
            assert key == keys[name] and depth == (1 if name == b"Root" else 2)
            end += 16
            tags = [134, 215] if depth == 1 else [3, 10, 15, 17, 34, 90, 94, 96, 105, 107, 127, 143, 242, 243]
            if name == b"P_spark_IMP":
                tags.insert(4, 22)
            assert components == len(tags)
            for expected_tag in tags:
                tag, length = struct.unpack_from("<II", data, end)
                assert tag == expected_tag and 0 < length <= len(data)-end-8
                raw = data[end+8:end+8+length]
                if tag == 15 and mounted:
                    label = ("parts_0" + chr(name[-1]) + "_HJ_VFX\0").encode("utf-16le")
                    assert length == 105 and raw[69:] == struct.pack("<I",len(label)) + label
                elif tag == 15:
                    assert length == 75 and raw[69:] == b"\x02\0\0\0\0\0"
                if tag == 96:
                    assert ("Art/VFX/UVS/Common/11_cm_spark_000.uvs\0").encode("utf-16le") in raw
                if tag == 242:
                    assert raw[8:12] == raw[28:32] == b"\0\0\xff\xff"
                end += 8 + length
        assert sha(data[end:]) == "14861175f03c883ec2d3c8040a9c8bd4accd61ce4087d2c7796f1c8b15ce0fb0"
        for word in ("via.effect.script", "app.Effect", "smk", "smoke", "flame", "CamShake",
                     "Filter", "Chroma", "Blur", "parts_", "trail", "VNS_", "lens", "glow"):
            if word == "parts_" and mounted:
                assert data.count(b"parts_") == 4 and data.count("parts_".encode("utf-16le")) == 8
                continue
            assert word.lower().encode() not in data.lower()
            assert word.lower().encode("utf-16le") not in data.lower()
    print("PASS 3 private particle trees, 4 model joints and 3 forearm sparks only, no filters, camera, lighting, smoke or nested actions")


def check_gear(files):
    """Walk deployed references, independently of the source archive."""
    base = "natives/stm/"
    gear = {k: v for k, v in files.items() if "it5104" in k or k == gear_source.PREFAB}
    assert len(gear) == 19 and gear.keys() == gear_source.layout().keys()
    assert sha(gear_source.cache_bytes(gear)) == gear_source.CACHE_SHA
    assert all(n.startswith((base+"w14/", base+"streaming/w14/")) for n in gear)
    assert sum("/streaming/" in n for n in gear) == 7
    # PFB.18 includes one root with nine components, no effect manager.
    data = gear[gear_source.PREFAB]
    assert struct.unpack_from("<4s5I4Q3i", data) == (b"PFB\0", 1, 4, 0, 0, 0, 68, 80, 112, 508, 0, -1, 9)
    assert struct.unpack_from("<4s5I3Q", data, 508) == (b"RSZ\0", 16, 10, 14, 0, 0, 88, 212, 200)
    ids = struct.unpack_from("<10I", data, 556)
    assert ids == (1, 2, 3, 4, 5, 6, 7, 9, 11, 13)
    types = [v for v, crc in struct.iter_unpack("<II", data[596:708])]
    assert types == [0, 0xc902a417, 0xdfac3046, 0xbe980941, 0xbc86cc1f, 0xcf318533,
                     0xb67210e9, 0xf9b54376, 0xe56de1d9, 0xf829f958, 0xcc3c1ca4,
                     0x6e765829, 0x05882a4b, 0xeff0c408]
    assert len(data) == 2244 and struct.unpack_from("<II", data, len(data)-8) == (1, 12)
    assert data[724:742] == "Gauntlet\0".encode("utf-16le")
    assert "epvr_".encode("utf-16le") not in data
    def resource(path, suffix):
        assert path.startswith("w14/")
        name = base + path.lower() + suffix
        if suffix in (".241111606", ".241106027"):
            assert gear[name.replace(base, base+"streaming/")]
        return gear[name]
    paths = []
    for pos, end in zip(struct.unpack_from("<4Q", data, 80), (206, 300, 414, 508), strict=True):
        ref = data[pos:end]
        assert ref.endswith(b"\0\0") and data[720:].count(ref) == 1
        start = data.index(ref, 720)
        assert struct.unpack_from("<I", data, start-4)[0]*2 == len(ref)
        paths.append(ref[:-2].decode("utf-16le"))
    mesh, mat, bank, joints = (resource(key, suffix) for key, suffix in
                               zip(paths, (".241111606", ".45", ".4", ".102"), strict=True))
    assert mesh.startswith(b"MESH") and mat.startswith(b"MDF\0")
    assert bank[4:8] == b"mbnk" and joints[4:8] == b"jcns"
    for joint in ("parts_0%d_HJ_VFX" % n for n in range(1,5)):
        assert (joint+"\0").encode() in mesh and (joint+"\0").encode("utf-16le") in joints
    motion = resource(bank[72:].decode("utf-16le").rstrip("\0"), ".992")
    assert motion[4:8] == b"mlst"
    table, = struct.unpack_from("<Q", motion, 16)
    assert struct.unpack_from("<I", motion, 48) == (3,)
    starts = struct.unpack_from("<3Q", motion, table)
    # Check the actual deploy, loop and retract frame boundaries used in Lua.
    for start, end, suffix, frames in zip(starts, (*starts[1:],len(motion)), ("000", "001_Loop", "002"), (25,50,15), strict=True):
        assert ("it5104_0000_0_" + suffix + "\0").encode("utf-16le") in motion[start:end]
        assert struct.unpack_from("<f", motion, start+96) == (frames,)
        assert struct.unpack_from("<H", motion, start+120) == (60,)
    textures = {s.decode("utf-16le") for s in re.findall(rb"(?:[ -~]\0){4,}", mat)
                if "it5104_".encode("utf-16le") in s and s.endswith(".tex".encode("utf-16le"))}
    assert len(textures) == 6
    for texture in textures:
        assert resource(texture, ".241106027").startswith(b"TEX\0")
    for blob in (data, mat, bank):
        for old in ("Art/Model/Item/it51/", "Motion/Gimmick/ItemModel/it5104_0000/"):
            assert old.encode("utf-16le") not in blob
    print("PASS 19 private model files including 7 streaming partners, 4 joint names, 3 clips, no embedded effect provider")


def check_arm(host,engine):
    cases = ("arm_ok arm_published arm_partial arm_switch arm_claim arm_failure arm_parent arm_disabled "
             "arm_foreign arm_bad_path arm_motion arm_foreign_bank arm_positive "
             "arm_close arm_close_end arm_close_timeout arm_close_swap arm_close_claim arm_close_hide "
             "arm_close_tent arm_close_replaced arm_close_restart arm_check_parent arm_check_started "
             "arm_check_multi arm_check_foreign arm_check_clip arm_close_nogetter arm_check_fault "
             "arm_request_load arm_request_ready arm_request_create arm_request_parent arm_request_joint arm_request_destroy").split()
    count = 0
    for provider in ("present", "absent"):
        modes = cases + (("arm_native arm_legacy arm_idle arm_idle_close arm_idle_handoff arm_idle_lost arm_idle_switch "
                          "arm_idle_owner arm_idle_effect arm_idle_foreign arm_idle_parent arm_idle_claim arm_idle_hide").split()
                         if provider == "present" else ["arm_provider_change"])
        for mode in modes:
            for shield in (True, False):
                h.case(h.lua54, host, engine, 10, mode, h.MODEL+h.read("arm120"), h.arm_setup(provider), SDK,
                       provider_mode=provider, shield_case=shield)
                count += 1
    print("PASS", count, "model mounting, joints, fault blocking and release cases with and without 1.20")


def check_p0(host, engine):
    count = 0
    for provider in ("absent", "present"):
        if provider=="present":
            h.case(h.lua54,host,engine,9,"g_damage",h.DRIVER,None,SDK,provider_mode=provider)
            count += 1
        for mode in ("g_hit_chord_tap", "g_hit_chord_hold", "g_hit_pose", "g_hit_paid", "g_move"):
            for drawn in ((False,) if mode=="g_move" else (False, True)):
                h.case(h.lua54,host,engine,10,mode,h.read("wp10_boost_interrupt"),
                       BOOT if provider=="absent" else h.BOOT,SDK,provider_mode=provider,drawn_g=drawn)
                count += 1
        for mode in ("dash_tap", "dash_tap_move", "dash_tap_switch", "dash_tap_damage",
                     "deferred_damage", "deferred_damage_hook", "deferred_combo", "interrupted"):
            h.case(h.lua54, host, engine, 10, mode, h.read("wp10_driver_lock"),
                   BOOT if provider == "absent" else h.BOOT, SDK, provider_mode=provider)
            count += 1
        for mode in ("held_z", "held_g"):
            h.case(h.lua54, host, engine, 10, mode, h.read("held_handoff"),
                   h.arm_setup(provider), SDK, provider_mode=provider)
            count += 1
        for via_ls in (False, True):
            for mode in ("sword", "axe", "g_sword"):
                h.case(h.lua54, host, engine, 10, mode, h.DRIVER, h.arm_setup(provider), SDK,
                       provider_mode=provider, handoff_vk=71 if mode=="g_sword" else 90, via_ls=via_ls)
                count += 1
    print("PASS", count, "sprint tap, G/Z interruption, held input and fractional transfers with/without provider")


def check_mounted_effects(host, engine):
    # Run the actual particle channel in the same frame as the paid weapon
    # activation. The original model and the WB14 copy must never be confused.
    fixture = h.cue_fixture().removeprefix(h.MODEL).split('if mode=="visible" then',1)[0]
    assert 'local nextid,scenario=5000,player_case' in fixture
    fixture = fixture.replace('local nextid,scenario=5000,player_case', 'local nextid,scenario=5000,"arm120"')
    fixture = fixture.replace('check(not target.dead and el.Owner==target', 'check(target==arm and not target.dead and el.Owner==target')
    assert 'check(target==arm' in fixture
    checks = h.read("arm120_cues").replace("-- EFFECT_FIXTURE", fixture)
    code = h.MODEL + h.read("arm120").replace("-- MOUNTED_CUES", checks)
    assert code.count("verify_sparks()") == 2
    for provider, mode in (("absent","arm_positive"), ("present","arm_positive"), ("present","arm_idle_handoff")):
        for shield in (False, True):
            h.case(h.lua54, host, engine, 10, mode, code, h.arm_setup(provider), SDK,
                   provider_mode=provider, shield_case=shield, expect_wb14_blue=True)
    print("PASS 6 paid activations with actual mounted spark channels, preference restoration and 1.20 takeover")
    cases = ("finished empty loop_empty element_changed list_lost container_lost "
             "retire_during_flag change_during_flag error refused").split()
    for provider in ("absent","present"):
        for shield in (False, True):
            for cleanup in cases:
                h.case(h.lua54, host, engine, 10, "arm_positive", code, h.arm_setup(provider), SDK,
                       provider_mode=provider, shield_case=shield, expect_wb14_blue=True, cleanup_case=cleanup)
    print("PASS", 4*len(cases), "spark completion, owner loss, cleanup failure and repeated release guards")


def check_media(files):
    """Undo the redirects using the final ZIP bytes, independently of the packer."""
    assert not any(name.startswith(("natives/stm/w14/hud_only/", "natives/stm/w14/ui020000/"))
                   or name.endswith("w14/catalog/hud.user.3") for name in files)
    for uri, (_, expected) in player_media.GUI_KEYS.items():
        raw = files[shared.target(uri)]
        if uri in shared.TEXTURES:
            assert struct.unpack_from("<4sI", raw) == (b"TEX\0", 241106027)
        for dep in shared.LINKS.get(uri, ()):
            private = (shared.private(dep) + "\0").encode("utf-16le")
            assert raw.count(private) == 1
            raw = raw.replace(private, (dep + "\0").encode("utf-16le"))
        assert sha(raw) == expected
    gui = files[shared.target(shared.GUI)]
    shared.validate_gui(gui, p.source("player/hud"))
    raw = files[shared.PREFAB_FILE].replace(shared.private(shared.GUI).encode("utf-16le"), shared.GUI.encode("utf-16le"))
    assert raw == files[p.RESOURCES[0]]
    base = files[shared.STM + "wb_boost/sound/wb14_gauntlet.user.3"]
    assert sha(base) == "ae8669b654ec8b966784f86e9400bdccc9de643f94ce24091ccfef0535b19fe0"
    identities = {ls120_audio.u32(v, 12) for k,v in files.items()
                  if k.endswith(".sbnk.1.x64") and k not in shared.BANK_FILES.values()}
    for key, stem, new, old, bus, refs, edits, expected in (
            ("gauntlet","wb14_arm_v120",0x1EE39660,0x96EF3C98,0x4E73AF4F,7,28,ls120_audio.BANKS["gauntlet"][1]),
            ("hud","wb14_hud_v120",0xC68D6913,0x29DF573F,0x48F0B18A,2,10,ls120_audio.HUD_SHA)):
        assert new not in identities and new != old
        identities.add(new)
        entry = files["natives/stm/w14/sound/" + stem + ".user.3"]
        assert entry.replace(stem.encode("utf-16le"), "wb14_gauntlet".encode("utf-16le")) == base
        raw = files["natives/stm/sound/wwise/" + stem + ".sbnk.1.x64"]
        assert ls120_audio.u32(raw,12) == new
        header, rows = ls120_audio.parse(raw)
        bus_body, = (b for t,b in rows if t == 8)
        assert ls120_audio.u32(bus_body) == bus
        assert sum(t == 1 and b[:4] in bus_body for t,b in rows) == refs
        actions = [b for t,b in rows if t == 3 and b[4:6] == b"\x03\x04"]
        assert len(actions)==edits and all(ls120_audio.u32(b,-8)==new for b in actions)
        assert raw.count(ls120_audio.dword(new)) == edits+1
        assert sha(raw.replace(ls120_audio.dword(new),ls120_audio.dword(old))) == expected
        assert {e for _,e in player_media.CUES[key].values()} <= {ls120_audio.u32(b) for t,b in rows if t==4}
        assert all(ls120_audio.dword(i) not in header[16:56] for i in (new,old))
    print("PASS exact 1.20 GUI and dependencies, pure-via HUD02 prefab, 2 full banks, buses, 9 bus states, 38 Play actions")


def artifacts(folder, protected):
    manifest = json.loads((folder / p.MANIFEST).read_text("utf8"))
    assert manifest["version"] == manifest["player_build"] == p.STANDALONE_BUILD == p.VERSION
    assert manifest["standalone"] and manifest["optional_ascendance"] == p.ORIGINAL
    assert not set(manifest) & {"before", "after", "required_ascendance"}
    name, = manifest["packages"]
    assert name == f"WB14-L0-{p.STANDALONE_BUILD}.zip"
    assert sha((folder / name).read_bytes()) == manifest["packages"][name]
    with zipfile.ZipFile(folder / name) as z:
        assert z.namelist() == sorted(manifest["files"])
        files = {n: z.read(n) for n in z.namelist()}
    assert p.cb.hashes(files) == manifest["files"]
    assert len({k.casefold() for k in files}) == len(files)
    assert {k.casefold() for k in files}.isdisjoint(k.casefold() for k in protected if k != "modinfo.ini")
    assert {n for n in files if n.endswith(".lua")} == {p.MAIN, p.ENGINE}
    assert not any(n.startswith(("natives/stm/gui/", "natives/stm/art/", "natives/stm/gamedesign/"))
                   or n.endswith((".pak", ".dll", ".json", ".toml")) for n in files)
    assert "version=" + p.STANDALONE_BUILD in files["modinfo.ini"].decode().splitlines()
    assert b"Requires the original" not in files["modinfo.ini"]
    assert b"REFramework with Loose File Loader" in files["modinfo.ini"]
    assert b"Optional D2D" in files["modinfo.ini"]
    assert set(manifest["shared_resources"]) == shared.resource_names()
    assert len(files) == 282 and not set(protected.values()).intersection(sha(data) for data in files.values())
    assert sha(files[p.RESOURCES[1]]) == p.CATALOG
    assert sha(files[p.RESOURCES[0]]) == shared.PROVIDER_SHA
    assert files[p.RESOURCES[0]].count((shared.GUI + "\0").encode("utf-16le")) == 2
    assert files[shared.CATALOG_FILE] == shared.private_catalog(files[p.RESOURCES[1]])
    for n, uri, other in ((p.RESOURCES[1], shared.PROVIDER_URI, shared.PRIVATE_URI),
                          (shared.CATALOG_FILE, shared.PRIVATE_URI, shared.PROVIDER_URI)):
        assert files[n].count((uri + "\0").encode("utf-16le")) == 2
        assert other.encode("utf-16le") not in files[n]
        assert shared.STM + uri + ".18" in files
    for source, paths in {**shared.LINKS, None: (shared.GUI,)}.items():
        data = files[shared.target(source) if source else shared.PREFAB_FILE]
        for path in paths:
            assert shared.target(path) in files
            assert path.encode("utf-16le") not in data
            assert data.count(shared.private(path).encode("utf-16le")) == (1 if source else 2)
    host, engine = (files[n].decode() for n in (p.MAIN, p.ENGINE))
    assert host.count(p.source(p.NATIVE)) == 1 and shared.FX not in host and shared.private(shared.FX) not in host
    assert host.count(shared.SPARK_URI) == 1
    descriptor = files[shared.ARM_CATALOG_FILE]
    assert descriptor == shared.arm_catalog(files[p.RESOURCES[1]])
    assert len(descriptor)==6196 and struct.unpack_from("<I",descriptor,5828)==(44,)
    assert descriptor[5928:6006] == ("Motion/Player/Weapon/Wp00/wp00.motbank\0").encode("utf-16le")
    assert descriptor.count(("w14/model/equip/_prefab/arm120/Gauntlet.pfb\0").encode("utf-16le")) == 2
    assert "Gauntlet.pfb" in host and "wb14_gauntlet.pfb" not in host
    assert manifest["arm_assets"] == gear_source.CACHE_SHA
    assert manifest["media_assets"] == player_media.CACHE_SHA
    assert sha(gear_source.cache_bytes({k:files[k] for k in shared.media_names()})) == player_media.CACHE_SHA
    assert gear_source.URI in host and gear_source.private(gear_source.BANK).lower() in host
    assert "GameDesign/Equip/_Prefab/Armor/Gauntlet.pfb" not in host
    check_gear(files)
    check_sparks(files)
    check_media(files)
    assert "cb_boost_scar" not in engine and "function rewards.scar_before" not in engine
    assert "app.mcEnemyScarManager" in host and "app.mcEnemyScarManager" not in engine
    assert f'local PLAYER_BUILD="{p.STANDALONE_BUILD}"' in host
    assert f'mod.wb14.PLAYER_BUILD=="{p.STANDALONE_BUILD}"' in engine
    print("PASS one full ZIP, 282 verified entries, two isolated GUI catalogs, dedicated assets, no original file collisions")
    return host, engine


def standalone_cases(lib, host, engine):
    before = 'local status=item(18,"app.cHunterStatus",{_AscendanceBoostAbility=ability})'
    poison = '''local status=item(18,"app.cHunterStatus",{})
function status:get_field(name)
    native_access=(native_access or 0)+1
    error("attempted instance access without provider")
end'''
    cues = h.cue_fixture()
    assert before in cues
    cues = cues.replace(before, poison).replace(
        "function sdk.create_resource(k,path)",
        'function sdk.create_resource(k,path)\n    if k~="via.motion.MotionBankResource" then assert(path:find("w14/VFX/",1,true)) end')
    cues += "\nassert(not native_access and sets==0)"
    modes = ("ignite z stowed_z restart ordinary expiry claim manual_yield switch foreign_user missing_joint "
             "missing_cog dead_provider takeover late_claim slot path no_method delayed late_bank").split()
    for mode in modes:
        h.case(lib, host, engine, 10, mode, cues, BOOT, SDK, provider_mode="absent", cue_clock="advancing",
               expect_wb14_blue=True)
    for mode in ("partial", "broken", "upgrade"):
        test = ('provider="present"\n' if mode == "upgrade" else "") + cues
        h.case(lib, host, engine, 10, "native", test+'\nassert(mod.stats.l0.mode=="unknown")', BOOT, SDK,
               provider_mode="absent" if mode == "upgrade" else mode, expect_unknown_audio=True)
    for mode in ("retail", "drawn", "interrupted", "deferred"):
        h.case(lib, host, engine, 10, mode, h.read("wp10_driver_lock"), BOOT, SDK, provider_mode="absent")
    h.case(lib, host, engine, 3, "absent_wp03", """
assert(not mod.active_plugin and not b.current() and not mod.native_hud.instance)
assert(mod.stats.l0.mode=="standalone" and not mod.stats.l0.adapter)
switch(10);assert(mod.active_plugin==mod.weapons[10])
switch(3);assert(not mod.active_plugin and not b.current() and not mod.native_hud.instance)
switch(9);assert(mod.active_plugin==mod.weapons[9])
switch(3);assert(not mod.active_plugin and not b.current() and not mod.native_hud.instance)
assert(mod.stats.errors==0)
""", BOOT, SDK, provider_mode="absent")
    print("PASS", lib.__name__, "28 no-provider / partial / changed-provider cases")
    glaive = ("dash_shift dash_late dash_mouse dash_pad dash_rebind "
              "dash dash_move dash_stop move_stop dash_interrupt dash_empty dash_alias dash_drawn move_alias").split()
    shield = ("sprint_shift sprint_sword sprint_axe sprint_stop sprint_stale sprint_interrupt sprint_refuse").split()
    for mode in glaive:
        h.case(lib, host, engine, 10, mode, h.read("wp10_driver_lock"), h.BOOT, SDK, provider_mode="present")
    if engine:
        for mode in ONE_PRESS:
            h.case(lib, host, engine, 9, mode, h.DRAW_BASE+h.read("wp09_one_press"), None, SDK, provider_mode="present")
        print("PASS", len(ONE_PRESS), "single-press CB draw cases with 1.20")
        for mode in shield:
            h.case(lib, host, engine, 9, mode, h.DRAW_BASE+h.read("wp09_draw"), None, SDK, provider_mode="present")
    h.case(lib, host, engine, 10, "z", h.cue_fixture(), h.BOOT, SDK, provider_mode="present",
           expect_wb14_blue=True, cue_clock="advancing")
    print("PASS", lib.__name__, len(glaive)+(len(shield) if engine else 0), "sprint cases and blue forearm")
    total = 0
    for weapon in ((10, 9) if engine else (10,)):
        for mode in MODES + CONTEXT + (CB if weapon == 9 else []):
            h.case(lib, host, engine, weapon, mode, h.read("recovery"), BOOT, SDK, provider_mode="absent",
                   scar_api=False if mode == "missing" else "refused" if mode == "refused" else True)
            total += 1
    print("PASS", lib.__name__, total, "no-provider recovery cases")
    if engine:
        cases = ("inactive", "limit", "capped_limit", "timed", "split_window", "focus_window",
                 "duplicate", "other_provider", "hud", "foreign", "small", "weak",
                 "hit", "animal", "missing_holder", "missing_basic", "wrong_basic", "no_category",
                 "reflect_error", "contact_swap", *CONTEXT)
        for weapon in (9, 10):
            for mode in cases:
                h.case(lib, host, engine, weapon, mode, h.read("recovery"), h.BOOT, SDK,
                       provider_mode="present", scar_api=True)
        print("PASS", len(cases)*2, "provider-present recovery cases")


def hud_routes(host, engine):
    count = 0
    for provider in ("present", "absent", "partial", "broken"):
        setup = h.BOOT if provider == "present" else BOOT
        modes = ("handoff", "instantiate_error", "source_changed") if provider in ("present", "absent") else ("unconfirmed",)
        for mode in modes:
            h.case(h.lua54, host, engine, 10, mode, h.read("hud_routes"), setup, SDK,
                   provider_mode=provider, scar_api=True)
            count += 1
    print("PASS", count, "HUD provider routes, catalog identity and session-long exception lockout")


def media_routes(host, engine):
    count = 0
    for provider in ("absent", "present"):
        setup = BOOT if provider == "absent" else h.BOOT
        modes = ["changed_bank_owner", "silent", "handover_audio", "glaive_hud", "shield_hud"]
        if provider == "absent":
            modes.extend(["cold_entry", "wrong_descriptor"])
        for mode in modes:
            h.case(h.lua54, host, engine, 10, mode, h.read("media_routes"), setup, SDK,
                   provider_mode=provider, scar_api=True)
            count += 1
    print("PASS", count, "cold HUD, independent bank routing, unverified IDs, alerts, toggles and handoff cases")


def startup_io(host, engine):
    before, sep, after = h.read("startup_io").partition("-- AFTER_BOOT")
    assert sep
    for mode in ("io_absent", "io_empty", "io_existing", "io_fallback", "io_bad"):
        h.case(h.lua54, host, engine, 10, mode, after, BOOT, SDK + "\n" + before,
               provider_mode="absent", scar_api=True)
    print("PASS first-run optional JSON, existing settings, coalesced status and locked-file recovery")


def no_provider_shield(host, engine):
    # Keep the original CB action setup. The wp03 leg is a stock weapon here.
    _, sep, rest = h.fixture("setup.lua").partition("\nobserver()\nswitch(10)")
    assert sep
    setup = BOOT + """
local function observer()
    switch(3)
    assert(not mod.active_plugin and not mod.weapons[3] and not mod.stats.weapon_host.engines.wp03)
    assert(not b.current() and not mod.native_hud.instance)
end
""" + sep + rest
    modes = ("hud catalog sword axe invalid reject switch replay ignition g_sword g_axe g_stowed g_hold "
             "g_empty g_disabled g_no_draw g_expire g_swap g_reject g_damage").split()
    for mode in modes:
        h.case(h.lua54, host, engine, 9, mode, h.DRIVER, setup, SDK, provider_mode="absent", scar_api=True)
    draws = ("stowed", "draw_axe", "draw_reject", "draw_empty", "draw_repeat", "draw_swap",
             "sprint_shift", "sprint_sword", "sprint_axe", "sprint_stop", "sprint_interrupt", "sprint_stale", "sprint_refuse")
    for mode in draws:
        h.case(h.lua54, host, engine, 9, mode, h.DRAW_BASE+h.read("wp09_draw"), setup, SDK,
               provider_mode="absent", scar_api=True)
    for mode in ONE_PRESS:
        h.case(h.lua54, host, engine, 9, mode, h.DRAW_BASE+h.read("wp09_one_press"), setup, SDK,
               provider_mode="absent", scar_api=True)
    print("PASS", len(ONE_PRESS), "single-press CB draw cases without provider")
    print("PASS", len(modes)+len(draws), "standalone CB input, ignition, declines and HUD cases")
    name = "boost/wp09_fx115"
    block = p.standalone_module(name, p.player_effects(p.source(name)))
    assert host.count(block) == 1
    source = h.fixture("effect.lua").replace("-- EFFECT", """
    mod.stats.player={generation=1}
    function mod.bracer_source() return "standalone" end
    function hunter.get_HunterStatus:get_field() error("absent provider queried") end
""" + block)
    modes = ("body canonical copy claimed engine other disabled missing_joint missing_cog bad_joint tent "
             "dead slot list foreign path timeout swapped loading substitute wrong_type dead_holder "
             "wrong_build stale_efx wrong_type_provider stale_serial pause unpaid late no_receipt expire swap toggle shrink").split()
    for mode in modes:
        lua = h.runtime(h.lua54)
        lua.globals().scenario = mode
        lua.globals().expect_wb14_blue = True
        try:
            lua.execute(source, name="@standalone/cb_effect.lua")
        except Exception:
            print("FAILED no-provider shield effect", mode)
            raise
    for mode in ("arm120", "arm120_loss"):
        lua = h.runtime(h.lua54)
        lua.globals().scenario = mode
        lua.globals().expect_wb14_blue = True
        lua.execute(source, name="@standalone/cb_model_effect.lua")
    print("PASS", len(modes)+2, "standalone CB forearm, model sparks, timers and cleanup cases")
    present = h.fixture("effect.lua").replace("-- EFFECT", """
    mod.stats.player={generation=1}
    function mod.bracer_source() return "provider" end
""" + block)
    for mode in ("body", "native", "takeover", "arm", "foreign", "expire", "stale_efx", "arm120", "arm120_loss"):
        lua = h.runtime(h.lua54)
        lua.globals().scenario = mode
        lua.globals().expect_wb14_blue = True
        lua.execute(present, name="@provider/cb_effect.lua")
    print("PASS 9 provider-present CB sparks, stale effect rejection and ownership cases")


def check(donor, template, original, package):
    protected = reference(original) if original else {}
    with zipfile.ZipFile(donor) as z:
        beta = z.read(shared.STM + shared.GUI.lower() + shared.INPUTS[shared.GUI])
        try:
            shared.validate_gui(beta, p.source("player/hud"))
        except AssertionError:
            pass
        else:
            raise AssertionError("converted GUI from hotfix.7 was accepted")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        cache = gear_source.CACHE
        media = player_media.CACHE
        if original:
            cache = root / "arm.zip"
            gear_source.export(original, cache)
            media = root / "media.zip"
            player_media.export(original, media)
        with patch.object(gear_source, "CACHE", cache), patch.object(player_media, "CACHE", media):
            a = p.make(donor, out=root/"a", template=template, standalone=True)
        for bad_cache in (root/"missing.zip", root/"foreign.zip"):
            if bad_cache.name == "foreign.zip":
                bad_cache.write_bytes(cache.read_bytes()[:-1] + b"x")
            with patch.object(gear_source, "CACHE", bad_cache), patch.object(player_media, "CACHE", media):
                try:
                    p.assemble(donor, template=template, standalone=True)
                except ValueError as error:
                    assert "model" in str(error)
                else:
                    raise AssertionError("missing or mismatched model was accepted")
            if bad_cache.exists():
                bad_cache.write_bytes(media.read_bytes()[:-1] + b"x")
            with patch.object(gear_source, "CACHE", cache), patch.object(player_media, "CACHE", bad_cache):
                try:
                    p.assemble(donor, template=template, standalone=True)
                except ValueError as error:
                    assert "media" in str(error)
                else:
                    raise AssertionError("missing or mismatched independent media were accepted")
        b = p.make(donor, original, root/"b", template, standalone=True)
        assert a.name == b.name
        for folder in (b, package):
            if folder:
                assert all((folder/f.name).read_bytes() == f.read_bytes() for f in a.iterdir())
        print("PASS reproducible from model and media caches with no FMM, bad caches rejected", a.name)
        host, engine = artifacts(package or a, protected)
        with patch.object(player_media, "CACHE", media):
            for bad in (None, root/"foreign.user.3"):
                if bad:
                    bad.write_bytes(bytes(6208))
                try:
                    p.assemble(donor, template=bad, standalone=True)
                except ValueError as error:
                    assert "template" in str(error)
                else:
                    raise AssertionError("invalid catalog accepted")
        for data in (b"", shared.GUI.encode("utf-16le")):
            try:
                shared.redirect(data, (shared.GUI,), copies=2)
            except ValueError:
                continue
            raise AssertionError("invalid prefab accepted")
        for data in (b"", shared.PROVIDER_URI.encode("utf-16le")):
            try:
                shared.private_catalog(data)
            except ValueError:
                continue
            raise AssertionError("incomplete or malformed catalog accepted")
        print("PASS missing and foreign catalogs, malformed binary references rejected")
    with zipfile.ZipFile(donor) as z:
        baseline = p.public_engine(z.read(p.ENGINE))
    script_cases(host, engine, baseline)


def script_cases(host, engine, baseline):
    mixed_builds(host, engine, baseline)
    check_arm(host,engine)
    check_p0(host,engine)
    check_mounted_effects(host,engine)
    standalone_cases(h.lua51, host, None)
    standalone_cases(h.lua54, host, engine)
    startup_io(host, engine)
    no_provider_shield(host, engine)
    hud_routes(host, engine)
    media_routes(host, engine)
    # Same compiled ZIP with a visible read-only 1.20 adapter.
    h.replay(h.lua54, host, engine)
    h.player_cases(h.lua54, host, engine, build=p.STANDALONE_BUILD)
    h.cue_cases(h.lua54, host, engine)
    h.driver_cases(h.lua54, host, engine)
    h.handoff_cases(h.lua54, host, engine)


def mixed_builds(host, engine, baseline):
    """A shared SDK version never makes the standalone and companion scripts interchangeable."""
    companion = p.player_scripts(baseline, standalone=False)
    for entry, sidecar, expected in (
        (host, companion[p.ENGINE].decode(), p.STANDALONE_BUILD),
        (companion[p.MAIN].decode(), engine, p.PLAYER_BUILD),
    ):
        h.case(h.lua54, entry, sidecar, 9, "mixed_player", """
            assert(mod.VERSION==expected_sdk and mod.PLAYER_BUILD==expected_build)
            tick(32,.1)
            local cb=mod.weapons[9]
            assert(mod.stats.ready and cb.load_failed and not cb.engine and not cb._installed)
            assert(mod.weapon_host.stats.load_errors==1 and not mod.active_plugin)
            assert(mod.stats.error:find("WB14 L0 player mismatch",1,true),mod.stats.error)
            assert(_G.WB14_HOST==prior_host and not package.loaded["wb14.wp09_engine"])
            cb.install();tick(4,.1)
            assert(mod.weapon_host.stats.load_errors==1 and not cb.engine and _G.WB14_HOST==prior_host)
            wpType=10;tick(4,.1)
            assert(mod.active_plugin==mod.weapons[10])
        """, setup="", before="local prior_host={};_G.WB14_HOST=prior_host",
               expected_sdk=p.VERSION, expected_build=expected)
    print("PASS mixed standalone and companion engines rejected in both directions, IG unaffected")


def public_scripts(donor):
    """CI has the public donor, but no local model, HUD template or audio cache."""
    data = donor.read_bytes()
    if sha(data) != p.PUBLIC:
        raise ValueError("Expected the verified public WB14 baseline")
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        engine = p.public_engine(z.read(p.ENGINE))
    scripts = p.player_scripts(engine, standalone=True)
    print("Standalone scripts only, no private media or package verification")
    for name in (p.MAIN, p.ENGINE):
        print(name, sha(scripts[name]))
    script_cases(scripts[p.MAIN].decode(), scripts[p.ENGINE].decode(), engine)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--release", type=Path, required=True)
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--hud-template", type=Path)
    mode.add_argument("--scripts-only", action="store_true", help="Run script cases against the pinned public donor")
    ap.add_argument("--ascendance", type=Path)
    ap.add_argument("--package", type=Path, help="Verify the built output folder byte-for-byte as well")
    args = ap.parse_args()
    if args.scripts_only:
        if args.ascendance or args.package:
            ap.error("Package or FMM verification needs --hud-template")
        public_scripts(args.release)
    else:
        check(args.release, args.hud_template, args.ascendance, args.package)
