"""Read-only WB14 receipt audit. No process, network or game folder operations."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path


COST = {"wp09": 100, "wp10": 200}
TARGETS = ("small", "natural", "four_wounds")
MAX_STEP = .25  # policy.advance rejects longer frames


def numbers(row, *fields):
    return all(type(row.get(k)) in (int, float) and math.isfinite(row[k]) for k in fields)


def identified(row):
    return (isinstance(row, dict) and isinstance(row.get("weapon"), str) and row["weapon"] in COST and
            all(type(row.get(k)) is int and row[k] >= 0 for k in ("generation", "serial")))


def close(actual, wanted):
    return type(actual) in (int, float) and math.isclose(actual, wanted, rel_tol=1e-6, abs_tol=1e-5)


def check_balance(row, cost, raw, scale):
    if (not numbers(row, "before", "after", "requested", "points")
            or not (0 <= row["before"] <= row["after"] <= cost * 3)):
        return False
    expected = min(raw * scale, cost * 3 - row["before"])
    return (close(row["requested"], raw) and close(row["points"], expected)
            and close(row["after"] - row["before"], expected))


def audit(snapshots):
    seen = {"hits": {}, "rewards": {}}
    groups, amounts, timed = {}, Counter(), {}
    examples = {wp: {} for wp in COST}
    errors = []

    def remember(kind, records, key, row):
        if key not in records:
            records[key] = row
        elif records[key] is not None and records[key] != row:
            errors.append([kind, key, "changed receipt"])
            records[key] = None  # Neither version can be used as evidence.

    for st in snapshots:
        for key in seen:
            total = st.get("contacts") if key == "hits" else (
                st["wounds"] + st.get("clashes", 0) if "wounds" in st else None)
            for row in st.get("recent_" + key) or ():
                n = row.get("seq") if isinstance(row, dict) else None
                if type(n) is not int or n < 1 or (total is not None and n > total):
                    errors.append([key, n, "invalid sequence"])
                    continue
                remember(key, seen[key], n, row)
        for label, window in (st.get("timed") or {}).items():
            if (not identified(window) or not numbers(window, "time") or window.get("mode") not in ("combat","natural")
                    or label != window["weapon"] + "_" + window["mode"]):
                errors.append([label, "invalid time window identity"])
                continue
            remember("timed", timed, (label, window["generation"], window["time"]), window)
    for n,r in sorted(seen["hits"].items()):
        if r is None:
            continue
        if not identified(r) or r.get("phase") not in ("active", "inactive", "ending"):
            errors.append(["hits", n, "invalid identity or phase"])
            continue
        wp = r["weapon"]
        cost = COST[wp]
        if r.get("fallback"):
            amounts[wp + ".fallback"] += 1
            continue
        category = r.get("category")
        if type(category) is not int or category not in (0, 1) or type(r.get("weak")) is not bool:
            errors.append(["hits", n, "unidentified target or part"])
            continue
        if (not numbers(r, "attack", "fixed") or min(r["attack"], r["fixed"]) < 0
                or r["attack"] + r["fixed"] <= 0 or (wp == "wp09" and r["attack"] <= 0)
                or (r.get("before") != 3*cost and not numbers(r, "focus"))):
            errors.append(["hits", n, "missing damage or focus"])
            continue
        # Compare directly to the 1.20 attack and class coefficients converted
        # into one stock of this weapon. A full stock can mask the actual rate.
        base = (r["attack"] + r["fixed"]) / 20 * (cost / 200)
        if category == 1:
            base /= 10
        if not r["weak"]:
            base /= 2
        if r["phase"] == "active":
            base /= 5
        focus = r.get("focus", 1)
        if type(focus) not in (int, float) or not 1 <= focus <= 4 or not check_balance(r, cost, base, focus):
            errors.append(["hits", n, "balance"])
            continue
        target = "small" if category else "large"
        part = "weak" if r["weak"] else "normal"
        status = "capped" if close(r["after"], cost * 3) else r["phase"]
        amounts[f"{wp}.{target}.{part}.{status}"] += 1
        if category == 1 and status != "capped" and r["points"] > 0:
            examples[wp].setdefault("small", r)
    for n,r in sorted(seen["rewards"].items()):
        if r is None:
            continue
        if (not identified(r) or r.get("phase") not in ("active", "inactive", "ending")
                or not numbers(r, "seconds", "timer_before", "timer_after")
                or type(r.get("count")) is not int):
            errors.append(["rewards", n, "invalid identity, phase or timer"])
            continue
        wp = r["weapon"]
        cost = COST[wp]
        event = r.get("kind")
        cap = r["count"]
        seconds = r["seconds"]
        if event not in ("wound", "clash") or (event == "clash" and wp != "wp09"):
            errors.append(["rewards", n, "unknown award"])
            continue
        raw = cost / 4 if event == "wound" else 100
        if not check_balance(r, cost, raw, 1):
            errors.append(["rewards", n, "balance"])
            continue
        if not 0 <= cap <= 3 or r["timer_before"] < 0 or not close(r["timer_after"] - r["timer_before"], seconds):
            errors.append(["rewards", n, "timer"])
            continue
        active = r["phase"] == "active" and r["timer_before"] > 0
        if not active:
            if seconds:
                errors.append(["rewards", n, "expired bonus"])
            continue
        key = (r["generation"], wp, r["serial"])
        seq = groups.setdefault(key, [])
        increment = 10 if event == "wound" else 4
        if (seconds not in (0, increment) or (not seconds and cap != 3)
                or (seconds and not cap)):
            errors.append(["rewards", n, "extension"])
            continue
        if seq and seq[-1]["seq"] == n - 1:
            prior = seq[-1]["count"]
            if r["timer_before"] > seq[-1]["timer_after"] + 1e-5:
                errors.append(["rewards", n, "unrecorded extension"])
                continue
            if cap != min(3, prior + 1) or seconds != (increment if prior < 3 else 0):
                errors.append(["rewards", n, "extension limit"])
                continue
        seq.append(r)
    for rows in groups.values():
        first = rows[:4]
        if (len(first) == 4 and first[3]["seq"] == first[0]["seq"] + 3
                and all(x["kind"] == "wound" for x in first)
                and [x["count"] for x in first] == [1, 2, 3, 3]
                and [x["seconds"] for x in first] == [10, 10, 10, 0]):
            wp = first[0]["weapon"]
            amounts[wp + ".four_wounds"] += 1
            examples[wp].setdefault("four_wounds", first)
    for r in timed.values():
        if r is None:
            continue
        wp, mode = r["weapon"], r["mode"]
        rate = (4 if mode == "combat" else 1) * COST[wp] / 200
        if (not numbers(r, "elapsed", "before", "after", "rate", "focus", "points")
                or not 10 - 1e-6 <= r["elapsed"] < 10 + MAX_STEP
                or type(r.get("frames")) is not int or r["frames"] * MAX_STEP < r["elapsed"] - 1e-6
                or not 0 <= r["before"] < r["after"] < 3 * COST[wp]
                or not close(r["rate"], rate) or not 1 <= r["focus"] <= 4
                or not close(r["points"], rate * r["focus"] * r["elapsed"])
                or not close(r["after"] - r["before"], r["points"])):
            errors.append([wp, mode, "time window"])
        else:
            amounts[wp + ".timed." + mode] += 1
            if mode == "natural":
                examples[wp].setdefault("natural", r)
    pending = [f"{wp}.{k}" for wp in COST for k in TARGETS if k not in examples[wp]]
    return {"counts": {k:len(v) for k,v in seen.items()}, "verified": dict(amounts),
            "examples": examples, "pending": pending, "errors": errors}


def exit_status(report, required=()):
    """Ordinary audits accept partial coverage. Explicit targets require all three receipts."""
    if report["runtime_issues"] or report["audit"]["errors"]:
        return 1
    if required and (any(report["missing"].values()) or
                     any(item.split(".")[0] in required for item in report["audit"]["pending"])):
        return 2
    return 0


def hud_matches(wp, mode, hud, ledger):
    """Check the ledger against GUI025000 readback, independently of its request."""
    cost = COST[f"wp{wp:02d}"]
    if (hud.get("controls") != 9 or hud.get("source") != mode
            or ledger.get("weapon") != f"wp{wp:02d}" or ledger.get("cost") != cost
            or hud.get("cost") != cost):
        return False
    reserve, remaining, duration = (ledger.get(k) for k in ("reserve", "remaining", "duration"))
    if not all(type(v) in (int, float) and math.isfinite(v) and v >= 0 for v in (reserve,remaining,duration)):
        return False
    active = ledger.get("phase") == "active" and remaining > 0
    if reserve > 3*cost or (active and remaining > duration):
        return False
    stocks = reserve / cost
    timer = remaining * 100 / duration if active else 0
    wanted = dict(Gauge_Max=600, Gauge_Threshold=200, Gauge_Current=stocks*200, Gauge_Timer=timer)
    params = hud.get("parameters") or {}
    readback = params.get("actual") or {}
    return (all(close(readback.get(k), v) for k,v in wanted.items())
            and params.get("serial") == ledger.get("serial")
            and params.get("stocks") == math.floor(stocks+1e-6)
            and close(params.get("seconds"), math.ceil(remaining*10)/10 if active else 0)
            and params.get("mode") == ("BOOST" if active else "ACTIVE" if stocks+1e-6 >= 1 else "CHARGE"))


def audio_counts(stats, mode):
    """Only closed requests are final. A pending request can still obtain an ID."""
    if "requests" not in stats:
        return None  # Older captures have totals only.
    expected = {"standalone": (0x1ee39660, 0xc68d6913), "provider": (0xd795df8e, 0x339babf2)}
    if mode not in expected or stats.get("source") != mode or (
            stats.get("arm_bank"), stats.get("hud_bank")) != expected[mode]:
        raise ValueError("audio bank source mismatch")
    result = {}
    for key in ("gauntlet", "hud"):
        counts = [stats.get(field, {}).get(key) for field in ("requests", "playing_ids", "closed_without_id")]
        if not all(type(n) is int and n >= 0 for n in counts):
            raise ValueError("invalid audio counts")
        requested, verified, closed = counts
        if requested < verified+closed:
            raise ValueError("inconsistent audio counts")
        result[key] = dict(requests=requested, playing_ids=verified, closed_without_id=closed,
                           pending=requested-verified-closed)
    if (sum(v["requests"] for v in result.values()) != stats.get("plays")
            or sum(v["playing_ids"] for v in result.values()) != stats.get("verified")):
        raise ValueError("inconsistent audio totals")
    return result


def handoff_state(row):
    """Release and a later paid entry are independent pieces of evidence."""
    if (not numbers(row, "generation", "offered", "paid", "frames") or row["frames"] < 1
            or row.get("weapon") not in COST or not row.get("from") or row["from"] == row["weapon"]
            or row.get("kind") not in ("driver", "boost", "both")):
        return "invalid"
    if "release_paid" not in row and "release_offered" not in row:
        return "held"
    if row.get("release_paid") != row["paid"] or row.get("release_offered") != row["offered"]:
        return "changed_while_held"
    routes = {"wp09": {"driver": ("sword", "axe"), "boost": ("neutral",)},
              "wp10": {"driver": ("spiral",), "boost": ("gesture",)}}
    if (row.get("next_paid") == row["paid"] + 1 and row.get("next_offered") == row["offered"] + 1
            and row.get("route") in routes[row["weapon"]].get(row["kind"], ())):
        return "released_then_paid"
    return "released"


def inspect(path, expected=None, standalone=False):
    series, issues, observations = [], [], []
    latest, cleanup, previous = {}, [], {}
    audio = {}
    handoffs, interruptions = {}, {}
    reported = set()
    modes, route, peak = Counter(), [], Counter()
    for line in path.read_bytes().splitlines(keepends=True):
        if not line.endswith(b"\n"):
            continue
        stamp, s = json.loads(line)
        if expected and s.get("player_build") != expected:
            raise ValueError("unexpected player build")
        # The same cumulative counters can appear in hundreds of frames.
        for key in ("status_failures", "status_recoveries"):
            value = s.get(key, 0)
            if type(value) is not int or value < 0:
                raise ValueError("invalid " + key)
            if value:
                peak[key] = max(peak[key], value)
        p = s.get("player", {})
        wp = p.get("active_wp")
        for label, row in (p.get("handoffs") or {}).items():
            state = handoff_state(row)
            key = (label, row.get("generation"))
            if state in ("invalid", "changed_while_held") and key not in reported:
                reported.add(key)
                issues.append([stamp, label, state])
            handoffs[key] = dict(row, state=state)
        # An exit could also be a dodge or voluntary cancellation. Keep the
        # observed action for comparison with the player's account.
        for weapon in COST:
            driver = s.get(weapon + "_driver") or {}
            for stage, prefix, name in (("input", "buffer_exit", "buffer_exit"), ("draw", "draw_exit", "draw_exit"),
                                        ("entry", "interrupt", "interrupt_action")):
                action = driver.get(name)
                if action:
                    key = (weapon, driver.get(prefix + "_generation"), driver.get(prefix + "_serial"), stage, action)
                    interruptions.setdefault(key, [stamp, *key])
        if not route or route[-1] != wp:
            route.append(wp)
        a, m, b = (s.get(k,{}) for k in ("arm_motion","bracer_model","bracer"))
        l0 = s.get("l0") or {}
        mode = l0.get("mode")
        modes[str(mode)] += 1
        if standalone and (mode != "standalone" or l0.get("adapter") is not False):
            issues.append([stamp, wp, "provider present or unknown"])
        hud = s.get("native_hud",{})
        sound = s.get("boost_audio") or {}
        try:
            counts = audio_counts(sound, mode)
        except (AttributeError, ValueError) as err:
            issues.append([stamp, wp, str(err)])
        else:
            if counts:
                audio = counts
        if wp in (9,10) and hud.get("number_fallback"):
            peak[f"wp{wp:02d}.fallback_samples"] += 1
        for fault, active in (("native HUD unavailable", hud.get("number_fallback") or hud.get("instantiate_failed")
                                or hud.get("state") in ("failed", "catalog_unavailable", "instantiate_blocked")),
                              ("HUD feedback", hud.get("feedback_error")), ("audio error", sound.get("error"))):
            if active and (wp, fault) not in reported:
                reported.add((wp, fault))
                issues.append([stamp, wp, fault])
        if wp in (9,10) and hud.get("drawing"):
            if hud.get("number_fallback") or not hud_matches(wp, mode, hud, b):
                issues.append([stamp, "hud", wp])
            else:
                peak[f"wp{wp:02d}.hud_samples"] += 1
                if hud.get("numbers"):
                    peak[f"wp{wp:02d}.numbers_present"] += 1
        for key,fx in (s.get("arm_effects") or {}).items():
            for field in ("plays","bursts","stops","ended","rejects"):
                name = key + ".fx." + field
                peak[name] = max(peak[name], fx.get(field) or 0)
            current = (fx.get("serial"),fx.get("cleanup_flash"),fx.get("cleanup_loop"),
                       fx.get("stops",0),fx.get("ended",0),fx.get("rejects",0))
            if any(current[1:3]) and previous.get(key) != current:
                cleanup.append([stamp,key,*current])
            previous[key] = current
            if fx.get("error"):
                issues.append([stamp,key,"effect failure"])
        for group, obj, fields in (("model",m,("spawns","destroys","lost")),
                                   ("motion",a,("plays","loops","retracts","closed","rejected"))):
            for key in fields:
                peak[group + "." + key] = max(peak[group + "." + key], obj.get(key) or 0)
        st = s.get("recovery", {})
        series.append(st)
        if s.get("errors") or p.get("blocked") or m.get("error") or a.get("error") or st.get("errors") or s.get("resources",{}).get("failures"):
            issues.append([stamp, wp, "runtime"])
        obs = [wp, p.get("generation"), b.get("serial"), b.get("phase"), m.get("private"),
               a.get("phase"), a.get("check"), a.get("bank_source"), a.get("finish")]
        if not observations or observations[-1][1:] != obs:
            observations.append([stamp, *obs])
        latest = {"at":stamp,"wp":wp,"phase":b.get("phase"),"reserve":b.get("reserve"),
                  "seconds":b.get("remaining"),"hud":hud.get("numbers"),"motion":a,
                  "sdk":s.get("weapon_sdk",{}),"driver":s.get("wp%02d_driver"%wp,{}) if wp in (9,10) else {}}
    if not series:
        issues.append(["no complete samples"])
    for key, row in audio.items():
        if row["closed_without_id"] and not row["playing_ids"] and not row["pending"]:
            issues.append([latest["at"], key, "no playing ID for closed requests"])
    result = audit(series)
    last = series[-1] if series else {}
    missing = {"hits":last.get("contacts",0)-result["counts"]["hits"],
               "rewards":last.get("wounds",0)+last.get("clashes",0)-result["counts"]["rewards"]}
    return dict(samples=len(series), modes=dict(modes), route=route, peak=dict(peak), changes=observations,
                handoffs=list(handoffs.values()), interruptions=list(interruptions.values()),
                missing=missing, audit=result, audio=audio, runtime_issues=issues, cleanup=cleanup, latest=latest)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("capture", type=Path)
    ap.add_argument("--build")
    ap.add_argument("--standalone", action="store_true", help="Require a confirmed absent adapter in every sample")
    ap.add_argument("--require-recovery", choices=sorted(COST), nargs="+", default=[],
                    help="Return 2 for missing receipts, small hit, natural window or four wounds on each selected weapon")
    ap.add_argument("--output", type=Path)
    args = ap.parse_args()
    report = inspect(args.capture, args.build, args.standalone)
    if args.output:
        with args.output.open("x", encoding="utf-8") as out:
            json.dump(report, out, ensure_ascii=False, indent=2)
    print(json.dumps({k:v for k,v in report.items() if k!="changes"},ensure_ascii=False))
    raise SystemExit(exit_status(report, args.require_recovery))
