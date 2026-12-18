"""Exercise reviewed adapters and a disposable third binding through the real builder."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT/"tests")]
import check_player as h
from bench.existing import lua51, lua54
from tools import build_player as player, player_registry as registry


def synthetic(root):
    shutil.copytree(ROOT/"docs/registry", root/"docs/registry")
    folder = root/"docs/registry"
    for name in ("src", "tests/player"):
        shutil.copytree(ROOT/name, root/name, ignore=shutil.ignore_patterns("engines"))
    (root/"tools").mkdir()
    shutil.copyfile(ROOT/player.NATIVE, root/player.NATIVE)
    slots = folder/"weapons.csv"
    data = slots.read_text("utf8")
    assert data.startswith("key,") and "wp00," in data and ",open," in data.splitlines()[1]
    slots.write_text(data.replace(",open,", ",active,", 1), encoding="utf8")
    for name, line in (("moves.csv", "wp00,test,,,1,0,,synthetic"),
                       ("resources.csv", "wp00,motion,1,tests/fixture.motbank.4")):
        path = folder/name
        path.write_text(path.read_text("utf8").rstrip()+"\n"+line+"\n", encoding="utf8")
    spec = folder/"player_adapters.json"
    data = json.loads(spec.read_bytes())
    route = {"fixture_route": "driver"}
    data["adapters"].append(dict(id="wp00", routes=route, hud="GUI025000",
        permissions=["observe","request","confirm"], bracer_animation="prefer_weapon",
        resources=dict(motion=[1], sound=[], effect=[registry.GAUNTLET+n for n in ("001","020")]),
        evidence=[dict(bank=1,motion=0)]))
    spec.write_text(json.dumps(data), encoding="utf8")
    entry = root/"src/weapons/wp00_fixture.lua"
    entry.write_text("""
do
    local p={id="wp00",wp_type=0,name="fixture"}
    function p.on_boost_start() p.starts=(p.starts or 0)+1 end
    function p.on_boost_end() p.finishes=(p.finishes or 0)+1 end
    function p.owns_receipt(token) return p.token==token end
    function p.on_teardown() p.token=nil end
    p.on_controller_change=p.on_teardown
    mod.register_weapon(p)
end
""", encoding="utf8")
    binding = dict(modules=("weapons/wp00_fixture",), test="binding_sample", owner="test",
                   arm="off", audio="shared", effect="shared", hosted=False, cost=80, seconds=17,
                   initial=80, natural=0, combat=0, scar=0)
    with patch.object(player, "ROOT", root), patch.dict(registry.APPROVED, wp00=route), \
            patch.dict(registry.BINDINGS, wp00=binding):
        for invalid in (dict(cost=0), dict(seconds=float("nan")), dict(initial=241),
                        dict(audio="unknown"), dict(test="missing"), dict(hosted=True),
                        dict(modules=("weapons/wp00_missing",)), dict(modules=binding["modules"]*2)):
            with patch.dict(binding, invalid):
                try:
                    player.host()
                except ValueError:
                    continue
                raise AssertionError(invalid)
        host = player.host().decode()
        assert host.count(entry.read_text("utf8")) == 1
        for lib in (lua51, lua54):
            exercise(lib, host, root)
            setup, sep, _ = h.cue_fixture().partition("local request,requested=")
            assert sep
            setup = setup.replace("mod.weapons[10],b.state", "mod.weapons[0],b.state")
            setup = setup.replace("mod.stats.glaive_cues,mod.stats.glaive_fx",
                                  "mod.stats.cues.wp00.audio,mod.stats.cues.wp00.visual")
            h.case(lib, host, None, 10, "sample_fx", "switch(0)\n"+setup+h.read("sample_cues"),
                   h.BOOT.replace("wpType==10 or wpType==9", "wpType==10 or wpType==9 or wpType==0"))
    print("PASS isolated compiled binding, 8 invalid declarations rejected")


def exercise(lib, host, root):
    boot = h.BOOT.replace("wpType==10 or wpType==9", "wpType==10 or wpType==9 or wpType==0")
    for key, binding in registry.BINDINGS.items():
        test = binding["test"]
        code = (root/"tests/player"/(test+".lua")).read_text("utf8")
        h.case(lib, host, None, 10, test, code, boot)


def main():
    if not __debug__:
        raise SystemExit("Checks require Python without -O")
    with tempfile.TemporaryDirectory() as d:
        synthetic(Path(d))
    host = player.host().decode()
    assert "fixture_route" not in host and "example_driver" not in host and "wp00" not in registry.APPROVED
    for lib in (lua51, lua54):
        exercise(lib, host, ROOT)
        h.case(lib, host, None, 10, "yield", h.MODEL+h.read("yield"))
        for mode in ("shutdown", "shutdown_failure", "refused", "controller", "bank", "stress", "reloads"):
            h.case(lib, host, None, 10, mode, h.read("lifetime"), h.BOOT)
    print("PASS registered bindings, cleanup faults, 1000 switches + 1000 cycles per Lua runtime")


if __name__ == "__main__":
    main()
