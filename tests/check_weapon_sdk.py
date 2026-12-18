"""Verify registered player capabilities, the production payment gate and real weapon routes."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT/"tests")]
import check_player as h
from bench.existing import lua51, lua54, runtime
from bench import wb
import build
from tools import build_player as player, player_registry as registry

GATE = ("blocked invalid_route wrong_route unused past_window activation restart reentrant payment_error "
        "payment_rejected fake_success permission_only after_payment foreign_ledger nested_pause nested_generation nested_switch generation "
        "expired clock_back serial lost_stock pause tent menu disabled owner control orphan cancel tamper "
        "other_weapon swap_back shutdown").split()


def manifests(source=ROOT):
    slots = wb.inspect_slots(build)["slots"]
    assert len(slots) == 14 and all(not s["observer_writes"] for s in slots.values())
    assert slots["wp03"]["player"] == "external_1.15" and slots["wp03"]["routes"] == {}
    assert slots["wp02"]["player"] == "none" and slots["wp02"]["diagnostics"] == "wp02_diagnostics.lua"
    assert {k: v["routes"] for k,v in slots.items() if v["routes"]} == registry.APPROVED
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        folder = root/"docs/registry"
        shutil.copytree(source/"docs/registry", folder)
        path = folder/"player_adapters.json"
        original = json.loads(path.read_bytes())
        registered = registry.load(player.VERSION, root)
        assert set(registered) == set(registry.APPROVED) == set(registry.BINDINGS)
        assert registered["wp09"]["routes"] == {"neutral":"boost", "sword":"driver", "axe":"driver"}
        assert registered["wp10"]["routes"] == {"gesture":"boost", "spiral":"driver"}
        ids = [a["id"] for a in original["adapters"]]
        shield, glaive = ids.index("wp09"), ids.index("wp10")
        cases = [
            (("sdk",), "1.0.0"), (("adapters",), []),
            (("adapters", shield, "id"), "wp03"), (("adapters", shield, "id"), "wp02"),
            (("adapters", shield, "hud"), "D2D"), (("adapters", shield, "bracer_animation"), "force_common"),
            (("adapters", glaive, "permissions"), ["write"]), (("adapters", shield, "module"), "../engine.lua"),
            (("adapters", glaive, "routes", "spiral"), "boost"), (("adapters", glaive, "resources", "motion"), [9320]),
            (("adapters", shield, "resources", "effect"), [registry.GAUNTLET+"009"]),
            (("adapters", glaive, "resources", "sound"), [1]), (("adapters", shield, "resources", "sound"), [True]),
            (("adapters", glaive, "resources", "motion"), [9600, 9600]), (("adapters", shield, "resources", "sound"), []),
            (("adapters", glaive, "evidence", 0, "motion"), 999), (("adapters", shield, "evidence"), []),
            (("adapters",), original["adapters"] * 2),
        ]

        def reject(raw):
            path.write_bytes(raw)
            try:
                registry.load(player.VERSION, root)
            except ValueError:
                return
            raise AssertionError("unsafe player manifest accepted")

        reject(path.read_bytes().replace(b'"sdk":', b'"sdk":"bad","sdk":'))
        for keys, value in cases:
            data = deepcopy(original)
            obj = data
            for key in keys[:-1]:
                obj = obj[key]
            obj[keys[-1]] = value
            reject(json.dumps(data).encode())
        print("PASS", len(cases)+1, "player registry refusals")


def run(lib, host, engine):
    code = (ROOT/"tests/weapon_sdk.lua").read_text(encoding="utf8")
    assert "DRAFT_INTENT" not in host and "-- OBSERVER wp02" not in host and "entry_mode" not in host
    for weapon in ("wp09", "wp10"):
        for mode in GATE:
            h.case(lib, host, engine, 10, mode, code, h.BOOT, weapon=weapon)
    print("PASS", runtime(lib).lua_implementation, 2*len(GATE), "production SDK scenarios",
          "packaged engine" if engine else "host bridge")


def recovery(lib, host, engine):
    modes = ("normal_cancel submit_error payment_error paid_error ownership_error cleanup_error lost_owner "
             "partial unconfirmed stale_error").split()
    for weapon in ("wp09", "wp10"):
        for mode in modes:
            h.case(lib, host, engine, 10, mode, h.read("sdk_recovery"), h.BOOT, weapon=weapon)
    print("PASS", runtime(lib).lua_implementation, 2*len(modes), "recovery scenarios",
          "packaged engine" if engine else "host bridge")


def example(host):
    # Never modify the registry, the release route table or the player's source.
    slots = wb.inspect_slots(build)["slots"]
    key = next((k for k,v in slots.items() if v["status"] == "open" and v["player"]=="none"
                and not v["observer"]), None)
    if key is None:
        raise RuntimeError("No free sample slot. Review the offline fixture before registering all weapons.")
    routes = registry.lua_routes(registry.load(player.VERSION))
    assert host.count(routes)==1 and "example_driver" not in host
    sample = routes[:-1] + '    '+key+'={example_driver="driver"},\n}'
    isolated = host.replace(routes, sample)
    for lib in (lua51, lua54):
        h.case(lib, isolated, None, 10, "sdk_example", h.read("sdk_example"), h.BOOT,
               example_key=key, example_slot=int(key[2:]))
        print("PASS", runtime(lib).lua_implementation, "isolated test weapon", key)


def cb_cases(host, engine):
    expected = {"sword": 2, "axe": 2, "g_twice": 3, "g_hold": 1, "g_stowed": 1,
                "g_sword": 1, "g_axe": 1, "g_shrink": 0, "g_lost": 0, "g_miss": 0,
                "g_reject": 0, "reject": 0, "switch": 0}
    source = h.DRIVER
    for mode, total in expected.items():
        script = """
            local request=mod.weapon_sdk.request
            local requests={}
            mod.weapon_sdk.request=function(id,command,route,expires)
                local ticket,why=request(id,command,route,expires)
                if ticket then requests[route]=(requests[route] or 0)+1 end
                return ticket,why
            end
            local function replay()
        """ + source + "\nend\nreplay()\n" + """
            if expected>0 then
                local route=cb_case:sub(1,2)=="g_" and "neutral" or cb_case
                assert(requests[route]==expected,cb_case.." via request")
            end
            mod.weapon_sdk.sync()
            local st=mod.stats.weapon_sdk
            assert(st.paid==expected and not st.pending,cb_case.." / "..st.paid)
        """
        h.case(lua54, host, engine, 9, mode, script, expected=total)
    print("PASS", len(expected), "packaged G and Z receipt counts")
    for route in ("sword", "axe"):
        h.case(lua54, host, engine, 9, route, h.DRAW_BASE + h.read("wp09_submit_error"))
    marker = '    if cb_case=="g_twice" then'
    assert marker in source
    gesture = source.replace(marker, h.read("wp09_gesture_error")+marker, 1)
    h.case(lua54, host, engine, 9, "g_submit_error", gesture)
    print("PASS packaged gesture, sword and axe submission faults, hold, release and retry")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", type=Path)
    parser.add_argument("--example-only", action="store_true", help="Run only the in-memory sample")
    args = parser.parse_args()
    host = player.host().decode()
    example(host)
    if args.example_only:
        raise SystemExit(0)
    manifests()
    for lib in (lua51, lua54):
        run(lib, host, None)
        recovery(lib, host, None)
    if args.release:
        _, scripts, _ = player.inputs(args.release)
        assert host == scripts[player.MAIN].decode()
        engine = scripts[player.ENGINE].decode()
        run(lua54, host, engine)
        recovery(lua54, host, engine)
        cb_cases(host, engine)
