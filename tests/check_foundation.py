"""Exercise reviewed adapters and a disposable third binding through the real builder."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import shutil
import sys
import tempfile
from unittest.mock import patch
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT/"tests")]
import build
from tools.build_motbank import build_motbank_v4
import check_player as h
from check_weapon_sdk import manifests
from bench.existing import lua51, lua54
from tools import build_player as player, player_registry as registry


# Only extend the mock GUI's owner list inside these isolated test states.
BOOT = h.BOOT.replace("wpType==10 or wpType==9", "wpType==10 or wpType==9 or wpType==test_slot")


def synthetic(root, hud, asc):
    shutil.copytree(ROOT/"docs/registry", root/"docs/registry")
    folder = root/"docs/registry"
    for name in ("src", "tests/player"):
        shutil.copytree(ROOT/name, root/name, ignore=shutil.ignore_patterns("engines"))
    (root/"tools").mkdir()
    shutil.copyfile(ROOT/player.NATIVE, root/player.NATIVE)
    slots = folder/"weapons.csv"
    with slots.open(encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    occupied = registry.BINDINGS.keys() | build.l0_observers().keys()
    vacant = next(r for r in rows if r["status"]=="open" and r["key"] not in occupied)
    key = vacant["key"]
    number = int(key[2:])
    vacant["status"] = "active"
    with slots.open("w", encoding="utf8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    with (folder/"resources.csv").open(encoding="utf-8-sig", newline="") as f:
        used = {int(r["id"]) for r in csv.DictReader(f) if r["kind"]=="motion"}
    bank_id = next(i for i in range(1,len(used)+2) if i not in used)
    bank = f"natives/stm/wb_boost/{key}/fixture.motbank.4"
    for name, line in (("moves.csv", f"{key},test,,,{bank_id},0,,synthetic"),
                       ("resources.csv", f"{key},motion,{bank_id},{bank}")):
        path = folder/name
        path.write_text(path.read_text("utf8").rstrip()+"\n"+line+"\n", encoding="utf8")
    spec = folder/"player_adapters.json"
    data = json.loads(spec.read_bytes())
    route = {"fixture_route": "driver"}
    data["adapters"].insert(0, dict(id=key, routes=route, hud="GUI025000",
        permissions=["observe","request","confirm"], bracer_animation="prefer_weapon",
        resources=dict(motion=[bank_id], sound=[], effect=[registry.GAUNTLET+n for n in ("001","020")]),
        evidence=[dict(bank=bank_id,motion=0)]))
    spec.write_text(json.dumps(data), encoding="utf8")
    directory = root/"src/player/adapters"
    directory.mkdir(exist_ok=True)
    entry = directory/f"{key}_fixture.lua"
    motion = f"natives/stm/wb_boost/{key}/fixture.motlist.992"
    assets = {bank: build_motbank_v4([(bank_id,f"wb_boost/{key}/fixture.motlist",0)]), motion:b"offline mock only"}
    digests = {name: hashlib.sha256(data).hexdigest() for name,data in assets.items()}
    entry.write_text("""
do
    local p={id="@ID@",wp_type=@SLOT@,name="fixture",bracer_animation=false}
    function p.install() if test_install_reject then return false end end
    function p.on_boost_start() p.starts=(p.starts or 0)+1 end
    function p.on_boost_end() p.finishes=(p.finishes or 0)+1 end
    function p.owns_receipt(token) return p.token==token end
    function p.on_teardown() p.token=nil end
    p.on_controller_change=p.on_teardown
    mod.register_weapon(p)
end
""".replace("@ID@", key).replace("@SLOT@", str(number)), encoding="utf8")
    binding = dict(modules=(f"player/adapters/{key}_fixture",), test="binding_sample", owner="test", assets=digests,
                   arm="off", audio="shared", effect="shared", hosted=False, cost=80, seconds=17,
                   initial=80, natural=0, combat=0, scar=0)
    with patch.object(player, "ROOT", root), patch.dict(registry.APPROVED, {key: route}), \
            patch.dict(registry.BINDINGS, {key: binding}):
        for invalid in (dict(cost=0), dict(seconds=float("nan")), dict(initial=241),
                        dict(audio="unknown"), dict(test="missing"), dict(hosted=True),
                        dict(modules=(f"player/adapters/{key}_missing",)), dict(modules=binding["modules"]*2),
                        dict(modules=(f"weapons/{key}_fixture",)), dict(test="binding_wp09")):
            with patch.dict(binding, invalid):
                try:
                    player.host()
                except ValueError:
                    continue
                raise AssertionError(invalid)
        with patch.object(build, "SRC_DIR", root/"src"):
            assert "wp02" in build.l0_observers() and key not in build.l0_observers()
        assert set(registry.extra_assets(root, (), inspect=True)[key]) == set(assets)
        directory = root/"assets"/key
        for name,data in assets.items():
            (directory/name).parent.mkdir(parents=True, exist_ok=True)
            (directory/name).write_bytes(data)
        assert registry.extra_assets(root, ()) == assets
        # Reordered lists with an additional approved weapon must also pass
        # the real registry and negative tests, with the five original routes.
        with patch.object(build, "WB14_ROOT", root), patch.object(build, "SRC_DIR", root/"src"):
            manifests(root)
        for conflict, expected in (({motion}, "conflicting"), (set(), "digest")):
            if not conflict:
                (directory/bank).write_bytes(b"corrupt")
            try:
                registry.extra_assets(root, conflict)
            except ValueError as exc:
                assert expected in str(exc)
            else:
                raise AssertionError("rejected asset expected")
        (directory/bank).write_bytes(assets[bank])
        # A third compiled binding uses its own stock, time and scar values.
        # No fixture is registered or packaged in a real player.
        with patch.dict(binding, dict(scar=20, natural=.4, combat=1.6)):
            bare = player.host(standalone=True).decode()
            setup = BOOT.replace("not mod.weapons[3].engine", "not mod.weapons[3]")
            for mode in ("inactive", "natural", "duplicate", "limit", "hit", "weak", "other_hit", "foreign",
                         "key_hit", "key_self", "key_mini", "key_swapped", "key_ignored", "key_enum"):
                h.case(lua54, bare, None, 10, mode, h.read("recovery"), setup, h.read("standalone_sdk"),
                       provider_mode="absent", scar_api=True, test_slot=number)
            print("PASS extra WB14 binding with an 80 point stock and 17 second clock, 14 recovery cases")
            for provider in ("present", "absent"):
                fixture = h.arm_setup(provider).replace("wpType==10 or wpType==9", "wpType==10 or wpType==9 or wpType==test_slot")
                for mode in ("arm_ok", "arm_published", "arm_claim", "arm_partial", "arm_switch", "arm_parent"):
                    h.case(lua54, bare, None, 10, mode, h.MODEL+h.read("arm120"), fixture, h.read("standalone_sdk"),
                           provider_mode=provider, test_slot=number)
            print("PASS extra weapon, 12 L0 arm mounting and handoff cases with and without 1.20")
        host = player.host().decode()
        assert host.count(entry.read_text("utf8")) == 1
        if hud:
            out = player.make(hud, asc, root/"dist")
            manifest = json.loads((out/player.MANIFEST).read_bytes())
            assert list(manifest["packages"]) == ["WB14-L0-"+player.PLAYER_BUILD+".zip"]
            with ZipFile(out/next(iter(manifest["packages"]))) as z:
                assert z.read(player.MAIN).decode() == host
                assert all(z.read(n) == data for n,data in assets.items())
                assert all(hashlib.sha256(z.read(n)).hexdigest() == digest for n,digest in manifest["files"].items())
                h.case(lua54, host, z.read(player.ENGINE).decode(), 10, "synthetic_player",
                       h.read("binding_sample"), BOOT, test_slot=number)
            print("PASS disposable player ZIP includes extra assets and excludes incomplete HUD02 update")
        for lib in (lua51, lua54):
            exercise(lib, host, root)
            h.case(lib, host, None, 10, "binding_refused", """
                local p=mod.weapons[test_slot]
                assert(p._installed==false and mod.stats.errors==1)
                wpType=test_slot;tick(8,.016)
                assert(not mod.active_plugin and not mod.weapon_sdk.current(p.id) and not p.starts)
                wpType=10;tick(3,.016)
                assert(mod.active_plugin==mod.weapons[10] and mod.stats.errors==1)
            """, BOOT, test_slot=number, test_install_reject=True)
            h.case(lib, host, None, 10, "undeclared_animation", """
                mod.weapons[test_slot].bracer_animation=nil
                switch(test_slot)
                b.state.reserve=240
                assert(b.activate("test"));tick(4,.016)
                assert(mod.stats.native2.animation.effective=="weapon" and mod.stats.arm_motion.plays==0)
            """, BOOT, test_slot=number)
            setup, sep, _ = h.cue_fixture().partition("local request,requested=")
            assert sep
            setup = setup.replace("mod.weapons[10],b.state", "mod.weapons[test_slot],b.state")
            setup = setup.replace("mod.stats.glaive_cues,mod.stats.glaive_fx",
                                  "mod.stats.cues[p.id].audio,mod.stats.cues[p.id].visual")
            h.case(lib, host, None, 10, "sample_fx", "switch(test_slot)\n"+setup+h.read("sample_cues"),
                   BOOT, test_slot=number)
            h.case(lib, bare, None, 10, "sample_fx", "switch(test_slot)\n"+setup+h.read("sample_cues"),
                   BOOT, h.read("standalone_sdk"),provider_mode="present",test_slot=number,expect_wb14_blue=True)
    print("PASS isolated compiled binding, 10 invalid declarations and 2 asset conflicts rejected")


def exercise(lib, host, root):
    for key, binding in registry.BINDINGS.items():
        test = binding["test"]
        code = (root/"tests/player"/(test+".lua")).read_text("utf8")
        h.case(lib, host, None, 10, test, code, BOOT, test_slot=int(key[2:]))


def failed_boot(lib, host):
    marker = "-- MODULE lifecycle"
    assert host.count(marker) == 1
    for mode, inject in (("partial_boot", 'error("before lifecycle")'),
                         ("core_failure", 'mod.input.install=function() error("during core install") end')):
        h.case(lib, host.replace(marker, inject+"\n"+marker), None, 10, mode, """
            tick(24,.1)
            assert(mod.startup.phase=="failed" and not mod.alive and not mod.stats.ready)
            assert(not _G.WildsBracer_All and not package.loaded["wb14.wp09_engine"])
            assert(mod.weapons[9].closed and not mod.weapons[9].engine.alive)
            assert(mod.stats.errors==1 and mod.startup.attempts==1)
        """, "")


def main():
    if not __debug__:
        raise SystemExit("Checks require Python without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hud02", type=Path)
    parser.add_argument("--ascendance", type=Path)
    args = parser.parse_args()
    if bool(args.hud02) != bool(args.ascendance):
        parser.error("Synthetic player ZIP verification requires both --hud02 and --ascendance")
    with tempfile.TemporaryDirectory() as d:
        synthetic(Path(d), args.hud02, args.ascendance)
    host = player.host().decode()
    assert "fixture_route" not in host and "example_driver" not in host
    for lib in (lua51, lua54):
        exercise(lib, host, ROOT)
        failed_boot(lib, host)
        h.case(lib, host, None, 10, "yield", h.MODEL+h.read("yield"))
        for mode in ("shutdown", "shutdown_failure", "refused", "controller", "bank", "stress", "reloads",
                     "close_on_switch", "close_on_start", "cache_replaced"):
            h.case(lib, host, None, 10, mode, h.read("lifetime"), h.BOOT)
    print("PASS registered bindings, yield, cleanup faults, 1000 switches, 1000 cycles, 100 loads per Lua runtime")


if __name__ == "__main__":
    main()
