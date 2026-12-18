"""Offline Windows regression for WB14 Setup. Only generated game fixtures are writable."""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import time
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools import build_installer as setup

ENTRY = "reframework/autorun/wb14_all_weapons_boost.lua"
ENGINE = "reframework/autorun/wb14/wp09_engine.lua"
CUSTOM = "reframework/data/wb14_all_config.json"
HUD02_SHA = "b892ab9698d1806af9019dd5bbce445186c8c45b5d80706d8e821f64c43cd1e6"
RC3_SHA = "1f0ba8db8dce4dacf7f31b9a71f283061910f349a1918cadc2cd26a803cce6c6"
SENTINELS = {CUSTOM: b"personal", "reframework/autorun/other.lua": b"other", "local.dat": b"keep"}


def fixture(base, seed, player):
    game = base/"自填目录 Game 01"
    home = base/"local"
    game.mkdir(parents=True)
    home.mkdir()
    (home/"fixture").write_text(str(game), "utf8")
    pe = bytearray(512)
    struct.pack_into("<H", pe, 0, 0x5A4D)
    struct.pack_into("<I", pe, 60, 128)
    struct.pack_into("<IH", pe, 128, 0x4550, 0x8664)
    struct.pack_into("<H", pe, 152, 0x20B)
    (game/"MonsterHunterWilds.exe").write_bytes(pe)
    (game/"re_chunk_000.pak").write_bytes(b"KPKA"+bytes(16))
    if seed == "core":
        with zipfile.ZipFile(home/"bad.zip", "w") as z:
            z.writestr("../dinput8.dll", b"invalid")
        with zipfile.ZipFile(home/"duplicates.zip", "w") as z:
            z.writestr("first/reframework-d2d.dll", b"one")
            z.writestr("second/reframework-d2d.dll", b"two")
    if seed in ("partial", "crash", "conflict", "hud02", "rc3"):
        complete = seed in ("hud02", "rc3")
        with zipfile.ZipFile(player) as z:
            for name in z.namelist():
                if name == "modinfo.ini" or (name == ENTRY and not complete):
                    continue
                dest = game/name
                setup.require(dest.resolve().is_relative_to(game) and not dest.exists(), name)
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(b"previous" if name == ENGINE and not complete else z.read(name))
    if seed == "junction":
        target = base/"outside"
        target.mkdir()
        setup.require(not (game/"reframework").exists(), "Occupied test link")
        subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
                        "$ErrorActionPreference='Stop'; New-Item -ItemType Junction -Path "
                        "'reframework' -Target $env:WB14_FIXTURE_TARGET | Out-Null"],
                       cwd=game, env=dict(os.environ, WB14_FIXTURE_TARGET=str(target)), check=True)
        setup.require((game/"reframework").is_junction(), "Expected an isolated directory junction")
    elif seed != "core":
        for name, data in SENTINELS.items():
            file = game/name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(data)
    return home, game


def snapshot(game):
    return {p.relative_to(game).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in game.rglob("*") if p.is_file()}


def catalog():
    """Keep the offline version list separate from the much smaller allowlist."""
    from tools import build_player
    table = {}
    for line in setup.framework_table().decode("ascii").splitlines():
        number, revision, digest = line.split()
        setup.require(number not in table and len(number) == 5 and number.isdecimal(), line)
        table[number] = (revision, digest)
    setup.require(len(table) == 175 and len({v[0] for v in table.values()}) == len(table), "Duplicate REF identity")
    setup.require(table["01427"][0].startswith("b47842c4") and table["01428"][0].startswith("d7d59ad1"),
                  "Wrong #1863 boundary")
    setup.require({k for k, (_, h) in table.items() if h != "-"} == {"01438", "01473"},
                  "Unreviewed REFramework DLL")
    payload = (setup.HERE/"Payload.cs").read_text("utf8")
    framework = (setup.HERE/"RefBuilds.cs").read_text("utf8")
    # Setup 1.0.1 remains pinned to the released P0 player while a candidate
    # is built independently. Verify both identities, including the ZIP bytes
    # and manifest pins, even on runners without the original artifacts.
    setup.require((setup.VERSION, setup.PLAYER, setup.MANIFEST, setup.PLAYER_SHA, setup.MANIFEST_SHA) == (
        "2.0.0-rc.3-hotfix.1", "WB14-L0-2.0.0-rc.3-hotfix.1.zip", "manifest-hotfix.1.json",
        "20b9996da1cdbcfaf64d58f8d395199ac337181b794ba98d53cf8d3405add9a0",
        "ae33ba04f0d2f9a8365f21ba56dec0c942ffe862e7c2e5e2a311a50c6f23bafd",
    ), "Unexpected released installer payload")
    setup.require(build_player.PLAYER_BUILD != setup.VERSION and build_player.MANIFEST != setup.MANIFEST,
                  "Local candidate overlaps the released setup identity")
    setup.require(all(value in payload for value in (setup.VERSION, setup.PLAYER_SHA, setup.MANIFEST_SHA,
                                                   setup.ASC_INDEX, build_player.ORIGINAL)), "Different EXE pins")
    setup.require(setup.REF_TABLE in framework, "Different runtime REF catalog")
    print("PASS offline installer catalog, 175 Nightly identities, 2 verified DLLs and release pins")


def check(args):
    setup.require(os.name == "nt" and sys.version_info >= (3, 12), "Use Python 3.12+ on Windows x64")
    player = args.player.resolve()
    manifest = args.manifest.resolve() if args.manifest else player.with_name(setup.MANIFEST)
    setup.inputs(player, manifest)
    deps = [s.resolve() for s in (args.ascendance, args.ref, args.d2d) if s]
    setup.require(len(deps) in (0, 3), "Provide all three optional dependency inputs or none")
    cases = ["core", "framework", "partial", "crash", "conflict", "junction", "full"]
    if args.rc3:
        setup.require(setup.sha(args.rc3.read_bytes()) == RC3_SHA, "Unexpected original rc.3 input")
        cases.insert(1, "rc3")
    if args.hud02:
        setup.require(setup.sha(args.hud02.read_bytes()) == HUD02_SHA, "Unexpected HUD02 input")
        cases.insert(1, "hud02")
    if args.preview:
        cases.insert(0, "preview")
    lab = ROOT/"dist/installer-tests"
    lab.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=lab) as folder:
        work = Path(folder)
        test = work/"Tests.exe"
        setup.compile_exe(test, player, manifest, ROOT/"tests/installer/Tests.cs")
        for case in cases:
            base = work/case
            source = {"hud02": args.hud02, "rc3": args.rc3}.get(case, player)
            home, game = fixture(base, case, source)
            if case == "rc3":
                before = snapshot(game)
            if case == "framework" and deps:
                # Keep the real DLL but contradict its revision in an isolated archive.
                if deps[1].suffix.lower() == ".zip":
                    with zipfile.ZipFile(deps[1]) as archive:
                        dll, = [archive.read(n) for n in archive.namelist()
                                if n.lower().split("/")[-1] == "dinput8.dll"]
                else:
                    dll = deps[1].read_bytes()
                with zipfile.ZipFile(home/"mixed.zip", "w") as archive:
                    archive.writestr("dinput8.dll", dll)
                    archive.writestr("reframework_revision.txt", "a"*40)
            if case == "hud02":
                setup.require(len(snapshot(game)) == 933 + len(SENTINELS) + 2, "Unexpected HUD02 runtime files")
                if deps:
                    subprocess.run([test, home, game, "prepare", *deps], check=True, cwd=base, timeout=240)
                before = snapshot(game)
            for mode in ([case, "recover"] if case == "crash" else [case]):
                extra = deps if mode in ("full", "hud02", "framework") else []
                start = time.monotonic()
                p = subprocess.run([test, home, game, mode, *extra], cwd=base, timeout=420)
                setup.require(p.returncode == (73 if mode == "crash" else 0), f"{mode} failed ({p.returncode})")
                print(f"{mode} {time.monotonic()-start:.1f}s", flush=True)
            setup.require(not list(game.rglob("*.tmp")), "Incomplete transaction")
            if case == "rc3":
                setup.require(snapshot(game) == before, "rc.3 one-file update restore mismatch")
                print("PASS original rc.3 upgrade and byte-exact restore", flush=True)
            if case == "hud02":
                setup.require(snapshot(game) == before, "HUD02 restore mismatch")
                print("PASS all 933 HUD02 runtime files and fixture sentinels restored", flush=True)
            if case == "junction":
                setup.require(not list((base/"outside").iterdir()), "Junction traversal")
                os.rmdir(game/"reframework")  # Remove only the test junction, never its target.
            elif case != "core":
                for name, data in SENTINELS.items():
                    setup.require((game/name).read_bytes() == data, f"Unexpected change to {name}")
            if case == "preview":
                for i in range(3):
                    data = (home/f"preview-{i}.png").read_bytes()
                    setup.require(data.startswith(b"\x89PNG") and len(data)>10000, "Missing UI preview")
                    (lab/f"preview-{i}.png").write_bytes(data)
    print("PASS isolated Windows setup regression", "with local prerequisites" if deps else "without external mods")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    select = ap.add_mutually_exclusive_group(required=True)
    select.add_argument("--player", type=Path)
    select.add_argument("--catalog-only", action="store_true", help="Offline cross-platform release and REF check")
    for flag in ("manifest", "ascendance", "ref", "d2d", "hud02", "rc3"):
        ap.add_argument("--"+flag, type=Path)
    ap.add_argument("--preview", action="store_true", help="Also render and verify editable directory UI")
    options = ap.parse_args()
    catalog()
    if not options.catalog_only:
        check(options)
