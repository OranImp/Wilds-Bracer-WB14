"""Offline checks for the player which has no Ascendance runtime dependency."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import tempfile
import tomllib
import zipfile

import check_player as h
from tools import build_player as p, player_shared as shared, player_sparks

SDK = h.read("standalone_sdk")
BOOT = h.BOOT.replace("not mod.weapons[3].engine",
                      "not mod.weapons[3] and not mod.stats.weapon_host.engines.wp03")
assert BOOT != h.BOOT
ONE_PRESS = ("tap_ready tap_idle tap_stop tap_moving tap_dash tap_axe tap_sample tap_poll_only "
             "tap_interrupted tap_refused wrong_motion retry_run retry_dodge retry_refused retry_timeout").split()
CONTEXT = ("ctx_direct ctx_holder ctx_next ctx_declined via_large via_small via_direct via_absent via_foreign "
           "via_switched via_bad_holder via_bad_context via_error via_retarget via_tag_only").split()
MODES = ("missing refused inactive natural limit full duplicate regrow_offscreen timeout ending hud hit weak small sensor other_hit "
         "animal shell bad_damage sensor_contact contact_swap invalid_then_valid no_category missing_holder missing_basic wrong_basic reflect_error stale_target bad_attack "
         "foreign no_key no_context tent pause healed wrong_index disabled no_master failed_read other_provider "
         "unchanged late_pause retired swap roundtrip serial lost_owner denied").split()
CB = "checkpoint old_checkpoint bad_count big_duration unready session quest mixed".split()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def reference(path):
    """Observe numeric settings in an optional, original 1.15 archive in memory only."""
    protected = p.original_files(path)
    with zipfile.ZipFile(path) as z:
        def read(suffix):
            name, = (name for name in z.namelist() if name.endswith("/" + suffix))
            return z.read(name)

        types = {v["name"]: v["fields"] for v in tomllib.loads(read("AscendanceLongSword.toml").decode("utf-8-sig"))["types"]
                 if "fields" in v}
        pak = read("AscendanceLongSword.pak")

    # Original 1.15 EPV. For both 001 and 020 the serialized ColorB
    # parameter is solid blue, not the white default on a bare element.
    off, = (off for lo, hi, off, n, raw, flags, _ in struct.iter_unpack("<IIQQQQQ", pak[16:16+116*48])
            if (lo, hi) == (3944914979, 1738533523) and n == raw == 5781 and not flags & 15)
    epv = pak[off:off+5781]
    assert sha(epv) == "eb746d29c4b278feb8078842064413dfe38f5b5cf9c2a52266bddd7779b5a82f"
    spark, = (pak[at:at+n] for lo, hi, at, n, raw, flags, _ in struct.iter_unpack("<IIQQQQQ", pak[16:16+116*48])
              if (lo, hi) == (3413905942, 1217205289) and n == raw == 23874 and not flags & 15)
    assert sha(spark) == player_sparks.SOURCE_SHA
    for pos in (1720, 2352, 4288):
        assert epv[pos:pos+12] == "ColorB".encode("utf-16le")
        assert struct.unpack_from("<I", epv, pos+36) == (0xFFFF0000,)
    print("PASS 1.15 original 000 spark source, 000/001/020 EPV ColorB")

    def settings(size, digest):
        data, = (pak[off:off+n] for _, _, off, n, raw, flags, _ in struct.iter_unpack("<IIQQQQQ", pak[16:16+116*48])
                 if n == raw == size and not flags & 15)
        assert sha(data) == digest
        r = struct.unpack_from("<Q", data, 32)[0]
        assert data[r:r+4] == b"RSZ\0"
        return data[r+struct.unpack_from("<Q", data, r+32)[0]:]

    raw = settings(520, "fd75fe199445263fb8deb7f7f1777bcc4177acd7b90086c29578ddee2a3b16a0")
    fields = types["app.user_data.AscendanceBoostParam"]
    assert fields[0]["type"] == "app.user_data.AscendanceGaugeLevel[]"
    start = 8 * len(types[fields[0]["type"][:-2]]) * 4
    assert struct.unpack_from("<9I", raw, start) == (8, 1, 2, 3, 4, 5, 6, 7, 8)
    fmt = "<" + "".join({"System.Int32": "i", "System.Single": "f"}[v["type"]] for v in fields[1:])
    values = {f["name"]: round(v, 5) for f, v in zip(fields[1:], struct.unpack(fmt, raw[start+36:]), strict=True)}
    expected = dict(_ConsumptionAmount=200, _BoostTime=24, _ScarBreakAmount=50, _ScarBreakTimerAmount=10,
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
    print("PASS original 1.15 only, 32 protected files, 16 settings and 138 attack coefficients")
    return protected


def check_sparks(files):
    """Parse the packed resources independently. Never accept a mixed node tree."""
    expected = {"001": (b"P_spark1", b"P_spark2"), "020": (b"P_spark_IMP",)}
    keys = {b"Root": 0xfdb0c0b3, b"P_spark1": 0x270a5f41,
            b"P_spark2": 0x1e1b8919, b"P_spark_IMP": 0xb602b884}
    names = {path for path in files if path.startswith("natives/stm/w14/") and ".efx." in path}
    assert names == set(shared.SPARK_FILES.values()) and set(shared.SPARK_FILES) == set(expected)
    for ident, particles in expected.items():
        data = files[shared.SPARK_FILES[ident]]
        assert data.count(b"efxr") == 1
        count, size = struct.unpack_from("<II", data, 8)
        assert data[:8] == b"efxr\x01\0\0\0" and count == len(particles)+1
        assert struct.unpack_from("<8I", data, 16) == (0, 0, 2, 0, 0, 0, len(particles), 0)
        start = 48 + size
        assert data[90:start].split(b"\0") == [b"Root", *particles, b""]
        for i, word in enumerate(("ColorA", "ColorB")):
            assert data[48+21*i:69+21*i] == (word+"\0").encode() + (word+"\0").encode("utf-16le")
            assert data[start+24*i+12:start+24*i+16] == b"\0\0\xff\xff"
        end = start + 48 + len(particles)*2
        assert data[start+48:end] == b"\xff\xff"*len(particles)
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
                if tag == 15:
                    assert length == 75 and raw[69:] == b"\x02\0\0\0\0\0"
                if tag == 96:
                    assert ("Art/VFX/UVS/Common/11_cm_spark_000.uvs\0").encode("utf-16le") in raw
                if tag == 242:
                    assert raw[8:11] == raw[28:31] == b"\0\0\xff"
                end += 8 + length
        assert sha(data[end:]) == "14861175f03c883ec2d3c8040a9c8bd4accd61ce4087d2c7796f1c8b15ce0fb0"
        for word in ("via.effect.script", "app.Effect", "smk", "smoke", "flame", "CamShake",
                     "Filter", "Chroma", "Blur", "parts_", "trail", "VNS_", "lens", "glow"):
            assert word.lower().encode() not in data.lower()
            assert word.lower().encode("utf-16le") not in data.lower()
    print("PASS 2 private particle trees, 3 sparks only, no model joints, camera, lighting, smoke or nested actions")


def artifacts(folder, protected):
    manifest = json.loads((folder / p.MANIFEST).read_text("utf8"))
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
    assert b"Requires the original" not in files["modinfo.ini"]
    assert set(manifest["shared_resources"]) == shared.resource_names()
    assert len(files) == 257 and not set(protected.values()).intersection(sha(data) for data in files.values())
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
    check_sparks(files)
    assert "cb_boost_scar" not in engine and "function rewards.scar_before" not in engine
    assert "app.mcEnemyScarManager" in host and "app.mcEnemyScarManager" not in engine
    assert p.STANDALONE_BUILD in host and p.STANDALONE_BUILD in engine
    print("PASS one full ZIP, 257 verified entries, two isolated GUI catalogs, dedicated assets, no original file collisions")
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
               provider_mode="absent" if mode == "upgrade" else mode)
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
        print("PASS", len(ONE_PRESS), "single-press CB draw cases with 1.15")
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
        cases = ("inactive", "limit", "duplicate", "other_provider", "hud", "foreign", "small", "weak",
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
             "g_empty g_disabled g_no_draw g_expire g_swap g_reject").split()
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
    print("PASS", len(modes), "standalone CB forearm ownership, timers and cleanup cases")
    present = h.fixture("effect.lua").replace("-- EFFECT", """
    mod.stats.player={generation=1}
    function mod.bracer_source() return "provider" end
""" + block)
    for mode in ("body", "native", "takeover", "arm", "foreign", "expire", "stale_efx"):
        lua = h.runtime(h.lua54)
        lua.globals().scenario = mode
        lua.globals().expect_wb14_blue = True
        lua.execute(present, name="@provider/cb_effect.lua")
    print("PASS 7 provider-present CB sparks, stale effect rejection and ownership cases")


def check(donor, template, original, package):
    protected = reference(original) if original else {}
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        a = p.make(donor, out=root/"a", template=template, standalone=True)
        b = p.make(donor, original, root/"b", template, standalone=True)
        assert a.name == b.name
        for folder in (b, package):
            if folder:
                assert all((folder/f.name).read_bytes() == f.read_bytes() for f in a.iterdir())
        print("PASS reproducible with no 1.15 input", a.name)
        host, engine = artifacts(package or a, protected)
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
    standalone_cases(h.lua51, host, None)
    standalone_cases(h.lua54, host, engine)
    no_provider_shield(host, engine)
    hud_routes(host, engine)
    # Same compiled ZIP with a visible read-only 1.15 adapter.
    h.replay(h.lua54, host, engine)
    h.player_cases(h.lua54, host, engine, build=p.STANDALONE_BUILD)
    h.cue_cases(h.lua54, host, engine)
    h.driver_cases(h.lua54, host, engine)
    h.handoff_cases(h.lua54, host, engine)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--release", type=Path, required=True)
    ap.add_argument("--hud-template", type=Path, required=True)
    ap.add_argument("--ascendance", type=Path)
    ap.add_argument("--package", type=Path, help="Verify the built output folder byte-for-byte as well")
    args = ap.parse_args()
    check(args.release, args.hud_template, args.ascendance, args.package)
