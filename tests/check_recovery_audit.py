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
        cases = ["limit","timed","key_small","key_small_weak","weak","hit","full","missing_holder"]
        if wp == 9:
            cases += ["mixed"]
        for case in cases:
            snapshots = []
            h.case(h.lua54,host,engine,wp,case,h.read("recovery")+"\ncollect(st)",q.BOOT,q.SDK,
                   provider_mode="absent",scar_api=True,collect=lambda st:snapshots.append(convert(st)))
            summary = audit.audit(snapshots*2)
            assert not summary["errors"],(wp,case,summary)
            prefix = f"wp{wp:02d}."
            counts = summary["verified"]
            if case == "timed":
                assert counts == {prefix+"timed.combat":1,prefix+"timed.natural":1}
            elif case == "limit":
                assert counts == {prefix+"four_wounds":1} and summary["counts"]["rewards"] == 5
            elif case == "missing_holder":
                assert counts == {prefix+"fallback":2}
            elif case in ("mixed","full"):
                assert not counts
            else:
                label = ("small" if "small" in case else "large") + (".weak" if "weak" in case else ".normal")
                assert counts == {prefix+label+".active":1,prefix+label+".inactive":1}
            collected[wp,case] = snapshots[0]
    print("PASS", len(collected), "replays, both ledgers, 10-second samples, clamp, fallback, mixed limit, duplicate snapshots")
    for case, field, i, prop, new in (
        ("limit","recent_rewards",3,"seconds",10),
        ("limit","recent_rewards",3,"timer_after",55),
        ("weak","recent_hits",0,"weak",False),
        ("key_small","recent_hits",1,"category",0),
        ("key_small_weak","recent_hits",0,"points",0),
        ("timed","timed","wp10_natural","rate",4),
    ):
        bad = deepcopy(collected[10,case])
        bad[field][i][prop] = new
        assert audit.audit([bad])["errors"],(case,field,i,prop)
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
    print("PASS 6 corrupt results rejected, partial write ignored, unexpected player version rejected")
    print("PASS independent mode, HUD readback, cleanup deduplication, missing and inconsistent evidence rejected")
    print("PASS native HUD vs fallback, audio source and counts, pending and unverified requests")


if __name__ == "__main__":
    parser = ArgumentParser()
    parser.add_argument("--release", type=Path, required=True)
    parser.add_argument("--hud-template", type=Path, required=True)
    args = parser.parse_args()
    files, _ = q.p.assemble(args.release, template=args.hud_template, standalone=True)
    check(files[q.p.cb.MAIN].decode("utf8"), files[q.p.ENGINE].decode("utf8"))
