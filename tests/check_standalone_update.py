"""Rehearse the 39-file HUD02 transition only inside disposable directories.

This test has no game-path option. It opens two authenticated local archives,
materializes just the affected WB14 resources and checks every move boundary.
"""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import sys
import tempfile
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tools import build_player as p, player_shared as shared


def sha(blob):
    return sha256(blob).hexdigest()


def layout(hud, folder):
    manifest = json.loads((folder / p.MANIFEST).read_text("utf8"))
    assert manifest.get("standalone") is True and manifest["player_build"] == p.STANDALONE_BUILD
    name, = manifest["packages"]
    assert name == f"WB14-L0-{p.STANDALONE_BUILD}.zip"
    assert sha(hud.read_bytes()) == p.cb.HUD_SHA
    assert sha((folder / name).read_bytes()) == manifest["packages"][name]
    targets = {p.MAIN, p.ENGINE, p.player_font.FONT}
    added = shared.resource_names()
    with zipfile.ZipFile(hud) as old, zipfile.ZipFile(folder / name) as new:
        names = {n.casefold(): n for n in old.namelist() if not n.endswith("/")}
        entries = {n: sha(new.read(n)) for n in new.namelist()}
        assert entries == manifest["files"]
        assert len(entries) == 282 and len({n.casefold() for n in entries}) == 282
        same, changes, additions = set(), set(), set()
        for path, digest in entries.items():
            if path == "modinfo.ini":
                continue
            assert path.startswith(("natives/stm/", "reframework/")) and ".." not in path and "\\" not in path
            other = names.get(path.casefold())
            if not other:
                additions.add(path)
            else:
                assert path == other
                (same if sha(old.read(other)) == digest else changes).add(path)
        assert changes == targets and additions == added and len(added) == 36 and len(same) == 242
        assert {p.RESOURCES[0], p.RESOURCES[1]} <= same
        before = {n: old.read(n) for n in sorted(targets)}
        after = {n: new.read(n) for n in sorted(targets | added)}
    print("PASS 242 unchanged including HUD02, 3 WB14 replacements, 36 private additions, no manager metadata in transition")
    return before, after


def write(root, files):
    for path, data in files.items():
        target = root / path
        target.parent.mkdir(exist_ok=True, parents=True)
        with target.open("xb") as f:
            f.write(data)


def check(root, expected, universe):
    for name in universe:
        target = root / name
        if name not in expected:
            if target.exists():
                raise FileExistsError(name)
        elif not target.is_file() or target.read_bytes() != expected[name]:
            raise ValueError(name)


def trial(root, old, new, cut=None, conflict=None):
    live, saved, next_set = (root / k for k in ("live", "saved", "next"))
    all_paths = set(old) | set(new)
    baseline = old.copy()
    if conflict:
        baseline[conflict] = b"unrelated writer"
    write(live, baseline)
    write(next_set, new)
    try:
        check(live, old, all_paths)
    except (ValueError, FileExistsError):
        assert conflict
        check(live, baseline, all_paths)
        return
    assert not conflict
    completed = []
    sequence = [(live, saved, n) for n in old]+[(next_set, live, n) for n in new]
    try:
        for i, (src, dst, n) in enumerate(sequence, 1):
            assert not (dst / n).exists()
            (dst / n).parent.mkdir(exist_ok=True, parents=True)
            (src / n).rename(dst / n)
            completed.append((src, dst, n))
            if cut == i:
                raise InterruptedError
        check(live, new, all_paths)
        check(saved, old, all_paths)
    except InterruptedError:
        assert len(completed) == cut
    finally:
        for src, dst, n in reversed(completed):
            assert not (src / n).exists()
            (dst / n).rename(src / n)
    check(live, old, all_paths)
    check(next_set, new, all_paths)


def exercise(before, after):
    with tempfile.TemporaryDirectory(prefix="wb14-standalone-test-") as tmp:
        root = Path(tmp)
        for old, new in ((before, after), (after, before)):
            with tempfile.TemporaryDirectory(dir=root) as case:
                trial(Path(case), old, new)
            for i in range(1, len(old)+len(new)+1):
                with tempfile.TemporaryDirectory(dir=root) as case:
                    trial(Path(case), old, new, cut=i)
            for path in sorted(old.keys() | new.keys()):
                with tempfile.TemporaryDirectory(dir=root) as case:
                    trial(Path(case), old, new, conflict=path)
    print("PASS two full transitions,", 2*(len(before)+len(after)), "interrupted move sequences rolled back and",
          2*len(before.keys() | after.keys()), "foreign files refused")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--hud02", type=Path, required=True)
    ap.add_argument("--package", type=Path, required=True)
    args = ap.parse_args()
    exercise(*layout(args.hud02, args.package))
