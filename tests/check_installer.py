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
P0_SHA = "20b9996da1cdbcfaf64d58f8d395199ac337181b794ba98d53cf8d3405add9a0"
PRIOR = {
    "rc3": RC3_SHA, "p0": P0_SHA,
    "previous": "4af631d66c7e5c57ba46817a40d2ac6d22fa8bd586fd70ebc507172f70cdc2e4",
    "hotfix9": "e4d21ed9e34661317836ea9bbd1bfd4663405c61f577084c519455a0b29f178e",
    "hotfix10": "fb1645641a660fe378fa1c2d39363da41913c1f489faccd42d15a8252aaa44e0",
}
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
    complete = seed in PRIOR or seed in ("hud02", "managed9")
    if complete or seed in ("partial", "crash", "conflict"):
        excluded = {"modinfo.ini", "screenshot.png"}
        if seed == "hud02":
            # Use only the historical WB14 assets. Never stage its bundled older Long Sword.
            excluded.update(line[66:] for line in (setup.HERE/"ascendance-1.15.sha256").read_text("ascii").splitlines())
        with zipfile.ZipFile(player) as z:
            for name in z.namelist():
                if name in excluded or (name == ENTRY and not complete):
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
    from bench.sdk_status import FORMAT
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
    # Exercise the catalog on CI without embedding local game files or requiring Windows.
    setup.require((setup.SETUP_VERSION, setup.VERSION, setup.PLAYER, setup.MANIFEST, setup.PLAYER_SIZE, setup.PLAYER_SHA,
                   setup.MANIFEST_SHA, setup.OPTIONAL_ASC, setup.ASC_INDEX) == (
        "1.2.0", "2.0.0", "WB14-L0-2.0.0.zip", "manifest.json", 19377682,
        "3c4e358f511d55efc1bb3a218866f7474c4bcd8aa15e1ef59d28fa674fe0fe0c",
        "5e861fa131526e7161e9b3731bfa1fd54dbcd5f4d23c7ce505d1ed3d391f33f8",
        "724b1a5ebf1cf8c2693ce9714f461f51f260a990374fd816a2435514ffd277f9",
        "b8efe8a09daaf03c38f3d5624eb84742dbe40c07e3ad3e12715e19d1fcc1dec0",
    ), "Unexpected installer payload")
    setup.require(build_player.STANDALONE_BUILD == setup.VERSION == build_player.VERSION == FORMAT
                  and build_player.PLAYER_BUILD == setup.VERSION + "+companion",
                  "Installer must use the standalone player")
    index = (setup.HERE/"ascendance-1.20.sha256").read_text("ascii").encode("ascii")
    setup.require(setup.sha(index) == setup.ASC_INDEX and len(index.splitlines()) == 34, "Changed 1.20 index")
    setup.require(all(value in payload for value in (setup.VERSION, setup.PLAYER_SHA, setup.MANIFEST_SHA,
                                                   setup.ASC_INDEX, setup.OPTIONAL_ASC)), "Different EXE pins")
    setup.require(f'const string SetupVersion = "{setup.SETUP_VERSION}";' in payload and
                  f'const string Version = "{setup.VERSION}";' in payload, "Different runtime versions")
    setup.require(f'version="{setup.SETUP_VERSION}.0"' in (setup.HERE/"app.manifest").read_text("utf8"),
                  "Different Windows manifest version")
    program = (setup.HERE/"Program.cs").read_text("utf8")
    setup.require('WB14.Setup.Payload.SetupVersion + "+player." + WB14.Setup.Payload.Version' in program and
                  program.count('WB14.Setup.Payload.SetupVersion + ".0"') == 2, "Different assembly versions")
    guide = (setup.HERE/"README.txt").read_text("utf8").splitlines()
    setup.require(guide[0].endswith(" " + setup.SETUP_VERSION) and "WB14 L0 " + setup.VERSION + " " in guide[1],
                  "Different setup guide versions")
    # Check the exact upgrade files in the public instructions as part of the existing offline CI job.
    for doc in ("README.md", "docs/INSTALLER.md", "docs/L0_STANDALONE.md"):
        text = (ROOT/doc).read_text("utf8")
        setup.require(setup.PLAYER in text and setup.NAME + ".zip" in text, "Stale player or assistant in " + doc)
    release = (ROOT/"docs/L0_STANDALONE.md").read_text("utf8")
    for name, digest in ((setup.PLAYER, setup.PLAYER_SHA), (setup.MANIFEST, setup.MANIFEST_SHA)):
        setup.require(any(name in line and digest in line for line in release.splitlines()),
                      "Stale release digest for " + name)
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
    if args.hotfix9:
        cases.insert(1, "managed9")
    for label, expected in PRIOR.items():
        source = getattr(args, label)
        if source:
            setup.require(setup.sha(source.read_bytes()) == expected, "Unexpected input " + label)
            cases.insert(1, label)
    if deps:
        cases.insert(1, "independent")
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
            source = getattr(args, case) if case in PRIOR or case == "hud02" else player
            if case == "managed9":
                source = args.hotfix9
            home, game = fixture(base, case, source)
            if case in PRIOR:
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
                setup.require(len(snapshot(game)) == 902 + len(SENTINELS) + 2, "Unexpected HUD02 runtime files")
                if deps:
                    subprocess.run([test, home, game, "prepare", *deps], check=True, cwd=base, timeout=240)
                before = snapshot(game)
            for mode in ([case, "recover"] if case == "crash" else [case]):
                extra = deps if mode in ("full", "hud02", "framework", "independent") else []
                start = time.monotonic()
                p = subprocess.run([test, home, game, mode, *extra], cwd=base, timeout=420)
                setup.require(p.returncode == (73 if mode == "crash" else 0), f"{mode} failed ({p.returncode})")
                print(f"{mode} {time.monotonic()-start:.1f}s", flush=True)
            setup.require(not list(game.rglob("*.tmp")), "Incomplete transaction")
            if case in PRIOR:
                setup.require(snapshot(game) == before, case + " update restore mismatch")
                print("PASS", case, "upgrade and byte-exact restore", flush=True)
            if case == "hud02":
                setup.require(snapshot(game) == before, "HUD02 restore mismatch")
                print("PASS 902 HUD02 files without older provider and fixture sentinels restored", flush=True)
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
    for flag in ("manifest", "ascendance", "ref", "d2d", "hud02", *PRIOR):
        ap.add_argument("--"+flag, type=Path)
    ap.add_argument("--preview", action="store_true", help="Also render and verify editable directory UI")
    options = ap.parse_args()
    catalog()
    if not options.catalog_only:
        check(options)
