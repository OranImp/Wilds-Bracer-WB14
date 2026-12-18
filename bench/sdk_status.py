"""Summarize a saved L0 observer status without exposing addresses or reading game files."""
import argparse
import json
import math
import re
from pathlib import Path

# The file format belongs to the observed SDK release. Require a schema review
# before accepting a newer version, even if that checkout can build it.
FORMAT = "2.0.0-rc.5"
DIAGNOSTIC_FORMATS = ("2.0.0-rc.3", "2.0.0-rc.4", "2.0.0-rc.5", "2.0.0")
SUPPORTED = ("2.0.0-rc.2", *DIAGNOSTIC_FORMATS)
STATES = {"no_status", "unavailable", "read_failed", "incomplete", "disabled", "unbound"}
BLOCKED = {"paused", "tent", "menu", "disabled", "no_player", "unbound", "weapon_clear"}
TRANSITIONS = {"idle", "activated", "active", "ended", "attached", "uncertain", "restarted"}
RESULTS = {"unavailable", "unconfirmed", "rejected", "adapter_error", "submitted"}


def table(value):
    return value if isinstance(value, dict) else {}


def integer(value):
    return (type(value) is int or (type(value) is float and value.is_integer())) and 0 <= value < 2**53


def number(value):
    return integer(value) or (type(value) is float and math.isfinite(value) and value >= 0)


def pose(raw, frame):
    p = table(raw)
    if not integer(p.get("frame")) or not 1 <= p["frame"] <= frame or type(p.get("drawn")) is not bool:
        return None
    if not p["drawn"]:
        return {"frame": p["frame"], "drawn": False}
    keys = ("seq", "bank", "motion", "index", "category")
    if (not all(integer(p.get(k)) and p[k] <= 2147483647 for k in keys)
            or not number(p.get("at")) or not isinstance(p.get("action"), str)
            or not re.fullmatch("[A-Za-z_][A-Za-z0-9_]{0,127}", p["action"])):
        return None
    return {k: p[k] for k in ("frame", "drawn", "action", "at", *keys)}


def event(raw, frame, mode):
    raw = table(raw)
    start, result = raw.get("frame"), raw.get("result")
    buttons = ("boost", "driver", "dodge")
    changes = ("different", "same_signature", "multiple_calls", "rewind")
    if (not integer(start) or not 1 <= start <= frame
            or result not in (*changes, "gap", "superseded", "pending", "no_change", "incomplete", "sheathed")
            or any(type(raw.get(k)) is not bool for k in buttons) or not any(raw[k] for k in buttons)):
        return None
    out = {k: raw[k] for k in ("frame", "result", *buttons)}
    for k in ("before", "pressed", "last_old", "after"):
        if k in raw:
            out[k] = pose(raw[k], frame)
            if not out[k]:
                return None
    if result == "incomplete":
        return out if not ("pressed" in out or "before" in out or "after" in out or "last_old" in out) else None
    if ("pressed" not in out or out["pressed"]["frame"] != start
            or out["pressed"]["drawn"] != (result != "sheathed")
            or ("before" in out and (out["before"]["frame"] != start-1 or not out["before"]["drawn"]))):
        return None
    if result in changes:
        delay, calls = raw.get("delay"), raw.get("entry_calls")
        if (not integer(delay) or delay > 24 or not table(out.get("after")).get("drawn")
                or not table(out.get("last_old")).get("drawn")
                or out["after"]["frame"] != start+delay or out["last_old"]["frame"] != start+delay-1
                or (delay == 0 and (out.get("before") != out["last_old"] or out["pressed"] != out["after"]))
                or (delay == 1 and out["last_old"] != out["pressed"])
                or (calls is not None and (mode != "hook" or not integer(calls)))
                or (result == "same_signature" and calls != 1)
                or (result == "multiple_calls" and (calls is None or calls < 2))):
            return None
        out.update(delay=delay, entry_calls=calls)
    elif "last_old" in out or "after" in out:
        return None
    return out


def diagnostics(data, name, row, phase, include_events):
    if data["version"] not in DIAGNOSTIC_FORMATS:
        return None
    view = table(table(data.get("diagnostics")).get(name))
    frame = view.get("frame_index")
    if (not integer(row.get("sample_index")) or frame != row["sample_index"]
            or view.get("ability_state") != row.get("state")):
        return None
    if row["state"] == "observed":
        if (phase not in TRANSITIONS or phase != row.get("transition") or not integer(row.get("frame_index"))
                or row["frame_index"] != frame or not number(row.get("gauge")) or not integer(row.get("condition"))
                or row["condition"] > 1 or (row["condition"] == 0) != (phase in ("idle", "ended"))):
            return None
    elif row["state"] not in ("unavailable", "no_status") or row["state"] != phase:
        return None
    return trace_summary(view, row, name, include_events)


def interval_coverage(view, mode, frame):
    raw = table(view.get("coverage"))
    first, count, gaps = (raw.get(k) for k in ("first_frame", "samples", "pose_gaps"))
    if (not all(integer(n) for n in (first, count, gaps)) or first < 1 or count < 1
            or first+count-1 != frame or gaps >= count or view["edge_count"] > count):
        return None
    keys = ("entry_samples", "entry_calls", "same_signature", "multiple_calls")
    result = {"first_frame": first, "samples": count, "pose_gaps": gaps}
    if not any(k in raw for k in keys):
        return result
    if mode != "hook" or not all(integer(raw.get(k)) for k in keys):
        return None
    samples, calls, same, multi = (raw[k] for k in keys)
    if (not 1 <= samples <= count-1-gaps or same+multi > samples or same+2*multi > calls
            or (not multi and calls > samples)):
        return None
    result.update({k: raw[k] for k in keys})
    return result


def perf_summary(data):
    raw = table(data.get("observer_perf"))
    count, errors = raw.get("samples"), raw.get("clock_errors")
    total, peak = raw.get("total_ms"), raw.get("max_ms")
    if (not integer(count) or count < 1 or not integer(errors)
            or not number(total) or not number(peak) or peak > total or total/count > peak+1e-6):
        return None
    return {"samples": count, "clock_errors": errors, "mean_ms": total/count, "max_ms": peak}


def trace_summary(view, row, name, include_events):
    frame, mode = view.get("frame_index"), view.get("entry_mode")
    if (not integer(frame) or frame < 1 or mode not in ("hook", "poll", "unavailable")
            or not integer(view.get("epoch")) or not view["epoch"] or not integer(view.get("edge_count"))
            or type(view.get("motion_continuous")) is not bool or type(view.get("continuous")) is not bool
            or (view["motion_continuous"] and not view["continuous"])):
        return None
    summary = {k: view[k] for k in ("frame_index", "epoch", "entry_mode", "edge_count",
                                    "continuous", "motion_continuous")}
    info = table(row.get("capabilities"))
    if info:
        def presence(v):
            return v if v in ("missing", "present") else "unknown"
        types = table(info.get("types"))
        summary["types"] = {k: presence(types.get(k)) for k in ("hunter", "ascendance", "boost_on", "boost_off", "passive")}
        summary["field"] = presence(info.get("field"))
        if integer(info.get("field_count")):
            summary["field_count"] = info["field_count"]
        if row.get("field_read") in ("present", "nil", "unreadable"):
            summary["field_read"] = row["field_read"]
    events = view.get("events")
    if isinstance(events, dict) and not events:
        events = []
    if not isinstance(events, list) or len(events) != min(96, view["edge_count"]):
        return None
    rows = []
    for raw in events:
        e = event(raw, frame, mode)
        if (e is None or (rows and e["frame"] <= rows[-1]["frame"])
                or (view.get("closed") is True and e["result"] == "pending")):
            return None
        rows.append(e)
    summary["retained"] = len(rows)
    summary["omitted"] = view["edge_count"]-len(rows)
    totals = {}
    for e in rows:
        totals[e["result"]] = totals.get(e["result"], 0) + 1
    summary["retained_results"] = totals
    if "coverage" in view:
        coverage = interval_coverage(view, mode, frame)
        if coverage is None:
            return None
        summary["coverage"] = coverage
    if name == "wp02":
        dodges = [e for e in rows if e["dodge"]]
        paired = [e["before"] for e in dodges if "before" in e]
        retail = [p["at"] for p in paired if p["bank"] == 20 and 86 <= p["motion"] <= 88]
        summary["retained_dodges"] = {
            "edges": len(dodges), "paired": len(paired), "retail_20_86_88": len(retail),
            "bank_520": sum(p["bank"] == 520 for p in paired),
            "bins": {"<35": sum(x < 35 for x in retail), "[35,48)": sum(35 <= x < 48 for x in retail),
                     "[48,50)": sum(48 <= x < 50 for x in retail), ">=50": sum(x >= 50 for x in retail)}}
    if include_events:
        summary["events"] = rows
    return summary


def summarize(data, *, include_events=False, last=False):
    """Only co-report a request if *this* sample and the history agree."""
    if not isinstance(data, dict) or data.get("version") not in SUPPORTED:
        raise ValueError("Expected an L0 observer status from " + ", ".join(SUPPORTED))
    if (not all(isinstance(data.get(k), dict) for k in ("player", "native2", "boost"))
            or not integer(data["native2"].get("samples")) or not integer(data["boost"].get("requests"))
            or not integer(data["boost"].get("submitted"))):
        raise ValueError("Expected the observer status, not a player or configuration file")
    perf = perf_summary(data)
    if last:
        view = table(data.get("last_diagnostic"))
        name, ability = view.get("weapon"), view.get("ability_state")
        if (data["version"] not in DIAGNOSTIC_FORMATS or view.get("closed") is not True or not isinstance(name, str)
                or not re.fullmatch(r"wp(?:0[0-9]|1[0-3])", name) or name in ("wp03", "wp09", "wp10")
                or ability not in ("observed", "unavailable", "no_status")):
            raise ValueError("No closed diagnostic interval")
        diag = trace_summary(view, view, name, include_events)
        if not diag or not diag["retained"]:
            raise ValueError("Invalid closed diagnostic interval")
        out = {"weapon": name, "ability": ability, "interval": "closed", "diagnostic": diag}
        if perf:
            out["session_perf"] = perf
        return out
    row = table(data["native2"].get("latest"))
    boost = data["boost"]
    active = data["player"].get("active_wp")
    name = f"wp{int(active):02d}" if integer(active) and active < 14 else None
    out = {"weapon": name, "ability": "unknown", "observation": "no_sample",
           "gauge": None, "serial": None, "request": None, "frame": None}
    if perf:
        out["session_perf"] = perf
    if data.get("ready") is not True:
        out["observation"] = "not_ready"
        return out
    if not name or name != row.get("weapon"):
        return out
    status, phase = row.get("state"), boost.get("state")
    if not isinstance(status, str) or not isinstance(phase, str):
        return out
    if status in STATES:
        out["ability"] = status
    elif status == "observed":
        out["ability"] = "observed"
    if phase in BLOCKED:
        out["observation"] = "ability_disabled" if status == "disabled" else phase
        return out
    diag = diagnostics(data, name, row, phase, include_events)
    if diag:
        out["diagnostic"] = diag
    if status != "observed":
        return out
    frame, condition, transition = row.get("frame_index"), row.get("condition"), row.get("transition")
    if (not integer(frame) or not integer(condition) or condition > 1
            or phase not in TRANSITIONS or phase != transition
            or (condition == 0) != (phase in ("idle", "ended"))
            or not number(row.get("gauge"))):
        out["observation"] = "incomplete"
        return out
    out.update(frame=frame, gauge=row["gauge"], observation=transition)
    serial = row.get("serial")
    if condition == 1:
        if (phase in ("active", "activated", "restarted") and row.get("continuous") is True
                and row.get("awaiting_receipt") is not True and integer(serial)
                and serial > 0 and integer(boost.get("serial")) and serial == boost["serial"]):
            out["serial"] = serial
        elif phase not in ("attached", "uncertain"):
            out["observation"] = "unconfirmed"
    last = table(boost.get("last_request"))
    result = last.get("result")
    if (name != "wp03" and last.get("weapon") == name and integer(last.get("frame"))
            and last["frame"] == frame and last.get("kind") in ("driver", "boost")
            and isinstance(result, str) and result in RESULTS and row.get("request") == result):
        out["request"] = {"kind": last["kind"], "result": result}
    return out


def compare(first, second):
    a, b = first.get("diagnostic"), second.get("diagnostic")
    if not a or not b or first.get("weapon") != second.get("weapon"):
        raise ValueError("Comparison requires two diagnostic traces for the same weapon")
    keys = ("field", "field_count", "field_read", "types", "entry_mode")
    changes = {k: [a.get(k), b.get(k)] for k in keys if a.get(k) != b.get(k)}
    if first["ability"] != second["ability"]:
        changes["ability"] = [first["ability"], second["ability"]]
    if "session_perf" in first and "session_perf" in second:
        changes["mean_ms_delta"] = second["session_perf"]["mean_ms"] - first["session_perf"]["mean_ms"]
    return {"first": first, "second": second, "changes": changes}


def read_snapshot(path):
    with path.open("rb") as source:
        raw = source.read(4 * 1024 * 1024 + 1)
    if len(raw) > 4 * 1024 * 1024:
        raise ValueError("Status is larger than 4 MiB")
    return json.loads(raw)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path, help="Copy of wb14_l0_native2_status.json")
    parser.add_argument("--events", action="store_true", help="Include validated input and pose records from this interval")
    parser.add_argument("--last", action="store_true", help="Select the last closed interval, including after shutdown")
    parser.add_argument("--compare", type=Path, help="Compare another saved trace for the same weapon")
    args = parser.parse_args()
    try:
        summary = summarize(read_snapshot(args.snapshot), include_events=args.events, last=args.last)
        if args.compare:
            other = summarize(read_snapshot(args.compare), include_events=args.events, last=args.last)
            summary = compare(summary, other)
    except (OSError, ValueError, RecursionError) as exc:
        parser.error(str(exc))
    print(json.dumps(summary, ensure_ascii=False, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
