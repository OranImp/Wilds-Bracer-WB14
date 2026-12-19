"""Check both diagnostic variants in memory. No process, file or network access from plugins."""
import argparse
from copy import deepcopy
from statistics import median
from time import perf_counter
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT/"tests")]
import build
import check_player as harness
from bench import sdk_status
from bench.existing import runtime, lua51, lua54

POLL = "provider inputs delays reentry references intervals history archive field_error nil_field unknown_schema".split()
HOOK = "delays reentry intervals references".split()
REJECT = "wrong_type no_hook null_hook".split()


def snapshot(obj, depth=0):
    if obj is None or type(obj) in (int, float, str, bool):
        return obj
    assert depth < 14
    fields = {k: snapshot(v, depth+1) for k, v in obj.items()}
    if fields and set(fields) == set(range(1, len(fields)+1)):
        return [fields[i] for i in range(1, len(fields)+1)]
    return fields


def archive(missing, present):
    assert "diagnostic" not in sdk_status.summarize(present)
    for version in ("2.0.0-rc.3", "2.0.0-rc.4", "2.0.0-rc.5", "2.0.0"):
        assert sdk_status.summarize({**missing, "version": version}, last=True) == sdk_status.summarize(missing, last=True)
    a = sdk_status.summarize(missing, last=True)
    b = sdk_status.summarize(present, last=True)
    assert a["interval"] == b["interval"] == "closed"
    assert "gauge" not in b and "request" not in b and "serial" not in b
    pair = sdk_status.compare(a, b)
    assert pair["changes"]["field_count"] == [26, 27]
    assert pair["changes"]["ability"] == ["unavailable", "observed"]
    assert pair["changes"]["field"] == ["missing", "present"]
    with tempfile.TemporaryDirectory() as tmp:
        files = [Path(tmp)/name for name in ("a.json", "b.json")]
        for path, data in zip(files, (missing, present)):
            path.write_text(json.dumps(data), encoding="utf8")
        cmd = [sys.executable, "-B", str(ROOT/"bench/sdk_status.py"), str(files[0]), "--last", "--compare", str(files[1])]
        assert json.loads(subprocess.check_output(cmd)) == pair
        invalid = deepcopy(present)
        invalid["last_diagnostic"]["weapon"] = "wp05"
        files[1].write_text(json.dumps(invalid), encoding="utf8")
        bad = subprocess.run(cmd, capture_output=True)
        assert bad.returncode == 2 and b"same weapon" in bad.stderr


def capture(label, stats, saved):
    data = {k: snapshot(stats[k]) for k in ("version", "ready", "player", "native2", "boost", "diagnostics", "observer_perf")}
    if label.startswith("archive_"):
        data["last_diagnostic"] = snapshot(stats["last_diagnostic"])
        saved[label] = data
        return
    data["diagnostics"]["wp02"]["data"]["address"] = 987654321
    out = sdk_status.summarize(data, include_events=True)
    assert "987654321" not in json.dumps(out)
    for version in ("2.0.0-rc.3", "2.0.0-rc.4", "2.0.0-rc.5", "2.0.0"):
        assert sdk_status.summarize({**data, "version": version}, include_events=True) == out
    diag = out["diagnostic"]
    assert diag["retained"] == len(diag["events"])
    assert sum(diag["retained_results"].values()) == diag["retained"]
    assert diag["omitted"] == {"history": 7, "performance": 32}.get(label, 0)
    cov = diag["coverage"]
    assert cov["samples"] == diag["frame_index"]-cov["first_frame"]+1
    perf = out["session_perf"]
    assert perf["samples"] >= cov["samples"] and 0 <= perf["mean_ms"] <= perf["max_ms"]
    if diag["entry_mode"] != "hook":
        assert "same_signature" not in cov and "entry_calls" not in cov
    if label == "reentry":
        if diag["entry_mode"] == "hook":
            assert cov["same_signature"] == cov["entry_calls"] == 1 and cov["multiple_calls"] == 0
        else:
            assert diag["retained_results"] == {"rewind": 1}
    if label == "gap":
        assert cov["pose_gaps"] >= 1 and cov["same_signature"] == cov["multiple_calls"] == 1
    legacy = deepcopy(data)
    del legacy["observer_perf"], legacy["diagnostics"]["wp02"]["coverage"]
    migrated = sdk_status.summarize({**legacy, "version": "2.0.0-rc.4"})
    assert "session_perf" not in migrated and "coverage" not in migrated["diagnostic"]
    if label == "performance":
        assert cov["samples"] >= 4096 and diag["edge_count"] == 128
        assert out["ability"] == "observed" and out["request"] is None
        return
    if label == "zero":
        assert diag["field"] == "present" and diag["field_read"] == "present"
        assert out["gauge"] == 0 and out["request"] == {"kind": "boost", "result": "unavailable"}
        return
    assert out["gauge"] is None and not out["request"] and not out["serial"]
    assert diag["field_count"] == 26 and diag["field"] == "missing" and diag["field_read"] == "nil"
    assert set(diag["types"].values()) == {"missing"}
    if label == "history":
        assert diag["edge_count"] == 103 and diag["retained"] == 96
    if label != "delays":
        return
    assert diag["retained_dodges"] == {"edges": 8, "paired": 8, "retail_20_86_88": 7, "bank_520": 1,
        "bins": {"<35": 1, "[35,48)": 1, "[48,50)": 2, ">=50": 3}}
    assert [e["delay"] for e in diag["events"][:7]] == [2, 1, 0, 0, 0, 13, 19]
    assert "events" not in sdk_status.summarize(data)["diagnostic"]
    for path, value in [
        (("version",), "2.0.0-rc.2"), (("ready",), False), (("player", "active_wp"), 9),
        (("boost", "state"), "paused"), (("native2", "latest", "sample_index"), 0),
        (("diagnostics", "wp02", "ability_state"), "observed"),
        (("diagnostics", "wp02", "epoch"), False), (("diagnostics", "wp02", "edge_count"), 1),
        (("diagnostics", "wp02", "events", 0, "last_old", "frame"), 0),
        (("diagnostics", "wp02", "events", 0, "before", "at"), float("nan")),
        (("diagnostics", "wp02", "events", 0, "before", "action"), "0x00BADBAD"),
        (("diagnostics", "wp02", "events", 0, "delay"), 4),
        (("diagnostics", "wp02", "coverage", "samples"), 0),
        (("diagnostics", "wp02", "coverage", "entry_calls"), -1),
    ]:
        changed = deepcopy(data)
        target = changed
        for k in path[:-1]:
            target = target[k]
        target[path[-1]] = value
        assert "diagnostic" not in sdk_status.summarize(changed, include_events=True), path
    with tempfile.TemporaryDirectory() as tmp:
        file = Path(tmp)/"status.json"
        file.write_text(json.dumps(data), encoding="utf8")
        report = subprocess.check_output([sys.executable, "-B", str(ROOT/"bench/sdk_status.py"), str(file), "--events"])
        assert json.loads(report) == out


def run(lib, source, case, mode):
    header = harness.MOCK["MOCK_HEADER"].replace("local wpType=10", "local wpType=2")
    script = (ROOT/"tests/sdk_diagnostics.lua").read_text("utf8").replace("-- TICK", harness.TICK)
    if case in ("broken_callback", "isolation"):
        # Only deliberately faulty callbacks use an instrumented in-memory module.
        hook = "return function(state,s)"
        body = (ROOT/"src/native2/weapons/wp02_diagnostics.lua").read_text("utf8")
        assert source.count(body) == 1 and body.count(hook) == 1
        probe = """
    assert(not s.gauge and not s.serial and s.active==nil and not s.condition and not s.request)
    assert(not s.handler and not s.hunter and not s.controller and not s.status and not s.motion)
    for _,v in pairs(s) do assert(type(v)=="boolean" or type(v)=="number" or type(v)=="string") end
    s.active=true;s.gauge=1000;s.boost_pressed=false;s.motion_frame=999
        """ if case == "isolation" else ' error("intentional callback failure") '
        source = source.replace(body, body.replace(hook, hook + probe))
    rt = runtime(lib)
    env = rt.globals()
    saved = {}
    env.scenario, env.expected_mode = case, mode
    if case == "performance":
        env.wall_time = perf_counter
    env.capture = lambda label, stats: capture(label, stats, saved)
    env.load_observer = rt.execute("return function()\n" + source + "\nend", name="@observer.lua")
    rt.execute(header+"\n"+script, name="@diagnostics/"+case+"-"+mode+".lua")
    if case == "performance":
        assert env.elapsed > 0
        return env.elapsed*1e6/4096
    if case == "archive":
        archive(saved["archive_missing"], saved["archive_present"])


def main():
    if not __debug__:
        raise SystemExit("Run without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--benchmark", action="store_true", help="Only compare mock replay cost for poll and hook")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        def get(trace):
            path = build.build_l0(Path(tmp), trace_entry=trace)
            assert ("EntryTrace" in path.name) == trace
            with ZipFile(path) as z:
                entry = "reframework/autorun/wb14_l0_native2.lua"
                assert z.namelist() == ["modinfo.ini", entry]
                code = z.read(entry).decode()
            assert all(s not in code for s in ("instantiate(", "changeActionRequest", "changeMotion(",
                       "wp03_engine", "wp09_engine", "set_field(", "d2d."))
            assert ("function native.read_entries" in code) == trace
            return code
        poll, hook = get(False), get(True)
        assert poll == get(False) and hook == get(True)
    for lib in (lua51, lua54):
        if args.benchmark:
            runs = {"poll": [], "hook": []}
            for trial in range(5):
                for mode in (("poll","hook") if trial%2==0 else ("hook","poll")):
                    runs[mode].append(run(lib, poll if mode=="poll" else hook, "performance", mode))
            costs = {k: median(v) for k,v in runs.items()}
            print("PASS", runtime(lib).lua_implementation,
                  "5 x 4096 mock ticks per mode, 128 inputs, retained 96, median us/tick",
                  json.dumps({k: round(v, 3) for k,v in costs.items()}),
                  "hook minus poll", round(costs["hook"]-costs["poll"], 3))
            continue
        for case in POLL + ["isolation", "broken_callback"]:
            run(lib, poll, case, "poll")
        for case in HOOK:
            run(lib, hook, case, "hook")
        for case in REJECT:
            run(lib, hook, case, "unavailable")
        print("PASS", runtime(lib).lua_implementation, len(POLL), "poll,", len(HOOK), "entry,",
              len(REJECT), "hook fallback, 2 fault injections")


if __name__ == "__main__":
    main()
