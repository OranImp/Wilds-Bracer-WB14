"""Exercise the exact public L0 package without game assets or hosted engines."""
import sys
import tempfile
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from bench.sdk_status import FORMAT
from bench.existing import literals, runtime, lua51, lua54
import build


def run():
    if not __debug__:
        raise SystemExit("Checks require Python without -O")
    entry = "reframework/autorun/wb14_l0_native2.lua"
    with tempfile.TemporaryDirectory() as temp:
        target = build.build_l0(Path(temp))
        assert build.L0_SDK_VERSION == build.L0_VERSION == FORMAT
        assert target.name == f"WB14-L0-SDK-{build.L0_SDK_VERSION}.zip"
        package = target.read_bytes()
        assert package == build.build_l0(Path(temp)).read_bytes()
        with ZipFile(target) as z:
            assert z.namelist() == ["modinfo.ini", entry]
            info = z.read("modinfo.ini").decode()
            assert f"version={build.L0_VERSION}\n" in info and "developer observer" in info
            main = z.read(entry).decode()
    assert all(name not in main for name in ("wp03_engine", "wp09_engine", "instantiate(",
               "changeMotion(", "changeActionRequest", "set_field(", "create_resource(", "d2d."))
    assert "GUI025000" in main
    assert f"SDK_VERSION='{build.L0_SDK_VERSION}'" in main
    assert build.L0_SDK_VERSION != build.SDK_VERSION
    for key in build.l0_observers():
        assert main.count("-- OBSERVER "+key+"\n")==1
    mocks = literals(ROOT / "test_wb14.py", {"MOCK_HEADER", "TESTS"})
    tick, marker, _ = mocks["TESTS"].partition("-- 1. Bootstrap")
    assert marker and mocks["MOCK_HEADER"].count("local wpType=10") == 1
    fixture = (ROOT / "tests/l0_observer.lua").read_text("utf8")
    cases = (ROOT / "tests/native2.lua").read_text("utf8")
    boost = (ROOT / "tests/l0_boost.lua").read_text("utf8")
    for lib in (lua51, lua54):
        # Any existing standalone (including a newly contributed weapon) wins.
        for slot in range(14):
            other = f"WildsBracer_Wp{slot:02}"
            runtime(lib).execute("\n".join([mocks["MOCK_HEADER"],"local mod=(function()",main,"end)()",
                                          tick,"tick(20,.12); assert(mod.alive)",f"_G.{other}={{}}",
                                          "tick(1,.02);assert(not mod.alive and not mod.active_plugin)"]))
        print("PASS standalone exclusion",lib.__name__,"14 slots")
        for first in (3, 9, 10):
            rt = runtime(lib)
            header = mocks["MOCK_HEADER"].replace("local wpType=10", f"local wpType={first}")
            runtime(lib).execute("\n".join([header,"local mod=(function()",main,"end)()",tick,boost]),
                                 name="@l0_boost.lua")
            rt.execute("\n".join([header, "local mod=(function()", main, "end)()", tick, fixture,
                                  cases, "resetCb();tick(2);assert(not mod.alive and not mod.stats.ready)",
                                  "assert(not mod.stats.native2.latest and mod.stats.errors==0)"]),
                       name="@l0_sdk.lua")
            print("PASS", rt.lua_implementation, "observation + boost lifecycle, initial weapon", first)
    print("WB14 L0 SDK", build.L0_VERSION, build.sha256(package))


if __name__ == "__main__":
    run()
