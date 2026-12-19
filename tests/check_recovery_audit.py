"""Independently replay receipts from the actual standalone Lua host and CB engine."""
from argparse import ArgumentParser
from copy import deepcopy
import json
from pathlib import Path
from tempfile import TemporaryDirectory

import check_standalone as q
from tools import recovery_audit as audit


def convert(value):
    if not hasattr(value, "items"):
        return value
    fields = {k:convert(v) for k,v in value.items()}
    if fields and set(fields) == set(range(1,len(fields)+1)):
        return [fields[k+1] for k in range(len(fields))]
    return fields


def check(host, engine):
    h = q.h
    collected = {}
    for wp in (9,10):
        cases = ["limit","capped_limit","timed","focus_window","split_window","key_small","key_small_weak",
                 "key_small_change","key_small_sequence","weak","hit","full","missing_holder"]
        if wp == 9:
            cases += ["mixed","clash_fourth"]
        for case in cases:
            snapshots = []
            body = "local function replay()\n"+h.read("recovery")+"\nend\nreplay();collect(mod.stats.recovery)"
            h.case(h.lua54,host,engine,wp,case,body,q.BOOT,q.SDK,
                   provider_mode="absent",scar_api=True,collect=lambda st:snapshots.append(convert(st)))
            summary = audit.audit(snapshots*2)
            assert not summary["errors"],(wp,case,summary)
            prefix = f"wp{wp:02d}."
            counts = summary["verified"]
            if case == "timed":
                assert counts == {prefix+"timed.combat":1,prefix+"timed.natural":1}
            elif case in ("split_window","focus_window"):
                assert counts == {prefix+"timed.natural":1}
                window = summary["examples"][prefix[:-1]]["natural"]
                assert window["frames"] == (41 if case=="split_window" else 40)
            elif case in ("limit","capped_limit"):
                assert counts == {prefix+"four_wounds":1} and summary["counts"]["rewards"] == (5 if case=="limit" else 4)
                fourth = summary["examples"][prefix[:-1]]["four_wounds"][-1]
                assert fourth["seconds"] == 0 and fourth["points"] == audit.COST[prefix[:-1]]/(8 if case=="capped_limit" else 4)
            elif case == "key_small_change":
                assert counts == {prefix+"large.normal.inactive":1,prefix+"small.normal.active":1}
                assert summary["examples"][prefix[:-1]]["small"]["focus"] == 1.25
            elif case == "key_small_sequence":
                assert counts == {prefix+"small.normal.inactive":1,prefix+"timed.natural":1,prefix+"four_wounds":1}
                assert set(summary["examples"][prefix[:-1]])==set(audit.TARGETS)
                assert summary["examples"][prefix[:-1]]["natural"]["frames"]==600
            elif case == "missing_holder":
                assert counts == {prefix+"fallback":2}
            elif case in ("mixed","full","clash_fourth"):
                assert not counts
            else:
                label = ("small" if "small" in case else "large") + (".weak" if "weak" in case else ".normal")
                assert counts == {prefix+label+".active":1,prefix+label+".inactive":1}
            collected[wp,case] = snapshots[0]
    print("PASS", len(collected), "replays, both ledgers, 10-second samples, clamp, fallback, mixed limit, duplicate snapshots")
    corrupt = (
        ("limit","recent_rewards",3,"seconds",10),
        ("limit","recent_rewards",3,"timer_after",55),
        ("limit","recent_rewards",3,"requested",0),
        ("limit","recent_rewards",2,"count",2),
        ("limit","recent_rewards",1,"points",0),
        ("weak","recent_hits",0,"weak",False),
        ("key_small","recent_hits",1,"category",0),
        ("key_small","recent_hits",1,"seq",8),
        ("key_small","recent_hits",0,"category",True),
        ("key_small","recent_hits",0,"focus",None),
        ("key_small_weak","recent_hits",0,"points",0),
        ("timed","timed","wp10_natural","rate",4),
        ("timed","timed","wp10_natural","frames",39),
        ("timed","timed","wp10_natural","elapsed",9.99),
    )
    for case, field, i, prop, new in corrupt:
        bad = deepcopy(collected[10,case])
        bad[field][i][prop] = new
        result = audit.audit([bad])
        assert result["errors"],(case,field,i,prop)
        if case=="limit":
            assert "wp10.four_wounds" in result["pending"]
    for wp in (9,10):
        name=f"wp{wp:02d}"
        data = deepcopy(collected[wp,"limit"])
        fourth = data["recent_rewards"][3]
        fourth["timer_before"] += 2
        fourth["timer_after"] += 2
        result = audit.audit([data])
        assert result["errors"] and name+".four_wounds" in result["pending"]
        for key in ("serial", "generation", "seq"):
            data = deepcopy(collected[wp,"capped_limit"])
            data["recent_rewards"][3][key] += 1
            assert name+".four_wounds" in audit.audit([data])["pending"]
        for kind in ("cap","too_long","conflict"):
            original = collected[wp,"timed"]
            data = deepcopy(original)
            win = data["timed"][name+"_natural"]
            if kind=="cap":
                win["after"] = audit.COST[name]*3
                win["before"] = win["after"]-win["points"]
            elif kind=="too_long":
                win.update(elapsed=11,frames=44,points=11*win["rate"])
                win["after"] = win["before"]+win["points"]
            else:
                win["after"] -= 1
                win["before"] -= 1
            result = audit.audit([original,data] if kind=="conflict" else [data])
            assert result["errors"] and name+".natural" in result["pending"]
        data = deepcopy(collected[wp,"key_small"])
        for row in data["recent_hits"]:
            row.update(before=3*audit.COST[name], after=3*audit.COST[name], points=0)
            del row["focus"]
        result = audit.audit([data])
        assert not result["errors"] and name+".small" in result["pending"]
        assert name+".small" in audit.audit([collected[wp,"missing_holder"]])["pending"]
        data = collected[wp,"key_small_sequence"]
        report = dict(audit=audit.audit([data]), runtime_issues=[], missing=dict(hits=0,rewards=0))
        assert audit.exit_status(report,[name])==0 and audit.exit_status(report,audit.COST)==2
        report["missing"]["rewards"]=1
        assert audit.exit_status(report,[name])==2 and audit.exit_status(report)==0
        report["runtime_issues"].append("blocked")
        assert audit.exit_status(report,[name])==1
    with TemporaryDirectory() as tmp:
        capture = Path(tmp)/"capture.jsonl"
        data = collected[10,"key_small"]
        sample = ["sample",dict(player_build=q.p.STANDALONE_BUILD, recovery=data, player=dict(active_wp=10),
                                status_failures=2, status_recoveries=1)]
        capture.write_bytes(((json.dumps(sample)+"\n")*2+"[partial").encode())
        report = audit.inspect(capture, q.p.STANDALONE_BUILD)
        assert report["samples"]==2 and report["audit"]["counts"]["hits"]==2
        assert report["peak"]["status_failures"]==2 and report["peak"]["status_recoveries"]==1
        assert not report["runtime_issues"]
        assert report["missing"] == dict(hits=0,rewards=0)
        try:
            audit.inspect(capture,"unrelated")
        except ValueError:
            pass
        else:
            raise AssertionError("accepted an unexpected player build")
        sample[1].update(
            l0=dict(mode="standalone",adapter=False),
            bracer=dict(weapon="wp10",cost=200,phase="active",serial=2,
                        reserve=236.5,remaining=20.01,duration=25),
            native_hud=dict(controls=9,cost=200,drawing=True,source="standalone",
                            parameters=dict(serial=2,stocks=1,mode="BOOST",seconds=20.1,
                                            actual=dict(Gauge_Max=600,Gauge_Threshold=200,
                                                        Gauge_Current=236.5,Gauge_Timer=80.04))),
            arm_effects=dict(wp10=dict(serial=2,cleanup_flash="finished",cleanup_loop="stopped",
                                       stops=1,ended=1,rejects=0)))
        def inspect(data):
            capture.write_bytes(((json.dumps(data)+"\n")*2).encode())
            return audit.inspect(capture,q.p.STANDALONE_BUILD,standalone=True)
        report = inspect(sample)
        assert not report["runtime_issues"] and report["peak"]["wp10.hud_samples"]==2
        assert report["cleanup"]==[["sample","wp10",2,"finished","stopped",1,1,0]]
        # A voluntary dodge and a hit both retire requests. Preserve the
        # observed action, never infer damage from a cancellation count.
        taken = deepcopy(sample)
        held = {"from":"wp09", "weapon":"wp10", "generation":3, "kind":"driver",
                "frames":6, "offered":4, "paid":2}
        taken[1]["player"]["handoffs"]={"wp10_driver":held}
        taken[1]["wp10_driver"] = dict(draw_exit="cDodge",draw_exit_generation=3,draw_exit_serial=2,
                                      buffer_exit="cRecoil",buffer_exit_generation=3,buffer_exit_serial=2,
                                      interrupt_action="cDamaged",interrupt_generation=3,interrupt_serial=2)
        report = inspect(taken)
        assert report["handoffs"][0]["state"]=="held" and len(report["interruptions"])==3
        assert [row[-1] for row in report["interruptions"]]==["cRecoil","cDodge","cDamaged"]
        held.update(release_offered=4,release_paid=2)
        assert inspect(taken)["handoffs"][0]["state"]=="released"
        held.update(next_offered=5,next_paid=3,route="spiral")
        assert inspect(taken)["handoffs"][0]["state"]=="released_then_paid"
        for key,new in (("route","gesture"),("next_paid",4),("next_offered",6)):
            assert audit.handoff_state({**held,key:new})=="released"
        held["release_paid"]=3
        assert inspect(taken)["runtime_issues"]==[["sample","wp10_driver","changed_while_held"]]
        held.update(weapon="wp09",kind="boost",route="neutral",release_paid=2)
        assert audit.handoff_state(held)=="invalid"
        held["from"]="wp10"
        assert audit.handoff_state(held)=="released_then_paid"
        for field, key, value in (("l0","mode","provider"),("l0","adapter",True),
                                  ("native_hud","source","provider"),("native_hud","controls",8),
                                  ("bracer","remaining",0),("bracer","reserve",230),("bracer","cost",100)):
            bad = deepcopy(sample)
            bad[1][field][key] = value
            assert inspect(bad)["runtime_issues"],(field,key)
        bad = deepcopy(sample)
        bad[1]["native_hud"]["parameters"]["actual"]["Gauge_Timer"] = 0
        assert inspect(bad)["runtime_issues"]
        bad = deepcopy(sample)
        bad[1]["native_hud"].update(number_fallback=True, numbers="1/3", drawing=False, controls=0)
        report = inspect(bad)
        assert report["runtime_issues"] and "wp10.hud_samples" not in report["peak"]
        assert report["peak"]["wp10.fallback_samples"]==2
        stats = sample[1]["boost_audio"] = dict(
            source="standalone",arm_bank=0x1ee39660,hud_bank=0xc68d6913,plays=3,verified=2,
            requests=dict(gauntlet=2,hud=1),playing_ids=dict(gauntlet=2,hud=0),
            closed_without_id=dict(gauntlet=0,hud=0))
        report = inspect(sample)
        assert not report["runtime_issues"] and report["audio"]["hud"]["pending"]==1
        assert report["audio"]["gauntlet"]["playing_ids"]==2
        stats["closed_without_id"]["hud"]=1
        assert inspect(sample)["runtime_issues"]==[["sample","hud","no playing ID for closed requests"]]
        stats["closed_without_id"]["hud"]=0
        for field, value in (("plays",4),("arm_bank",0xd795df8e),("verified",3),
                             ("requests",{}),("source","provider"),("playing_ids",dict(gauntlet=3,hud=0))):
            bad=deepcopy(sample)
            bad[1]["boost_audio"][field]=value
            assert inspect(bad)["runtime_issues"],field
        capture.write_bytes(b"[partial")
        assert audit.inspect(capture)["runtime_issues"]
    print("PASS",len(corrupt),"corrupt results rejected, partial write ignored, unexpected player version rejected")
    print("PASS no credit for a fourth clash, mixed serial/generation, gaps, full hits or invalid windows")
    print("PASS held, release, later payment and route mismatches, interrupted action deduplication")
    print("PASS independent mode, HUD readback, cleanup deduplication, missing and inconsistent evidence rejected")
    print("PASS native HUD vs fallback, audio source and counts, pending and unverified requests")


if __name__ == "__main__":
    parser = ArgumentParser()
    parser.add_argument("--release", type=Path, required=True)
    parser.add_argument("--hud-template", type=Path, required=True)
    args = parser.parse_args()
    files, _ = q.p.assemble(args.release, template=args.hud_template, standalone=True)
    check(files[q.p.cb.MAIN].decode("utf8"), files[q.p.ENGINE].decode("utf8"))
