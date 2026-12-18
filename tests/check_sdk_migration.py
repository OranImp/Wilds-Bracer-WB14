"""Run the real upgrade tool against wp02 in isolated rc.5 and release checkouts."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import shutil
import sys
import tempfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from bench import wb
from bench.sdk_status import FORMAT

RC3, RC4, RC5, FINAL = "2.0.0-rc.3", "2.0.0-rc.4", "2.0.0-rc.5", "2.0.0"
LEGACY = ("2.0.0-alpha.2", "2.0.0-rc.2")


def checkout(root, target):
    # Keep both targets in their own modules; no edits to the live version.
    root.mkdir()
    source = wb.read(ROOT/"build.py")
    assert FORMAT in (RC5, FINAL) and source.count(f'L0_VERSION = "{FORMAT}"') == 1
    (root/"build.py").write_text(source.replace(f'L0_VERSION = "{FORMAT}"',
                                                f'L0_VERSION = "{target}"'), encoding="utf8")
    shutil.copytree(ROOT/"src", root/"src", ignore=shutil.ignore_patterns("engines"))
    (root/"tools").mkdir()
    shutil.copyfile(ROOT/"tools/wp03_ascendance_115.lua", root/"tools/wp03_ascendance_115.lua")
    return wb.load_build(root)


def check(folder):
    prior = checkout(folder/"prior", RC4)
    candidate = checkout(folder/"candidate", RC5)
    release = checkout(folder/"release", FINAL)
    key = "wp02"
    original = ROOT/"src/native2/weapons/wp02.json"
    meta = json.loads(original.read_bytes())
    assert meta["sdk"] == FORMAT and meta["diagnostics"] == "wp02_diagnostics.lua"

    def path(build):
        return build.SRC_DIR/"native2/weapons/wp02.json"

    def migrate(build, raw, version):
        file = path(build)
        file.write_bytes(raw)
        wb.migrate(build, key, True)
        assert file.read_bytes() == raw
        wb.migrate(build, key, False)
        new = raw.replace(version.encode(), build.L0_SDK_VERSION.encode())
        assert file.read_bytes() == new
        # Idempotence means not even attempting another replace.
        with patch.object(wb, "replace_manifest", side_effect=AssertionError):
            wb.migrate(build, key, False)
        assert file.read_bytes() == new
        return new

    def reject(build, raw, error):
        file = path(build)
        file.write_bytes(raw)
        try:
            wb.migrate(build, key, False)
        except (SystemExit, ValueError, OSError) as exc:
            assert error in str(exc), str(exc)
        else:
            raise AssertionError("accepted invalid migration")
        assert file.read_bytes() == raw

    def fixture(version, diagnostic):
        data = {**meta, "sdk": version}
        if not diagnostic:
            del data["diagnostics"]
        return b"\xef\xbb\xbf" + json.dumps(data, indent=4).replace("\n", "\r\n").encode()

    for version in (*LEGACY, RC3, RC4):
        for diagnostic in (False, True):
            raw = fixture(version, diagnostic)
            if diagnostic and version in LEGACY:
                for build in (candidate, release):
                    reject(build, raw, "Legacy manifests")
                continue
            via = migrate(candidate, raw, version)
            assert migrate(release, via, RC5) == migrate(release, raw, version)
            assert migrate(candidate, migrate(prior, raw, version), RC4) == via
    reject(prior, fixture(RC5, True), "Only ")
    for build in (candidate, release):
        for version in ("1.0.0", "2.0.0-rc.1", "2.0.0-rc.6", "2.1.0"):
            reject(build, fixture(version, False), "Only ")
        raw = fixture(RC3, True)
        reject(build, raw[:-1], "Expecting")
        reject(build, raw.replace(b'"sdk":', b'"sdk":"1.0.0","sdk":'), "duplicate")
        reject(build, raw.replace(b"GUI025000", b"D2D"), "GUI025000")
        reject(build, raw.replace(b"wp02_diagnostics.lua", b"wp02_lost.lua"), "Missing")
        reject(build, raw.replace(b"wp02_diagnostics.lua", meta["module"].encode()), "separate module")
        with patch.object(Path, "replace", side_effect=OSError("locked")):
            reject(build, raw, "locked")
        file = path(build)
        changed = raw + b" "
        file.write_bytes(changed)
        try:
            wb.replace_manifest(file, raw, b"overwrite")
        except SystemExit as exc:
            assert "changed" in str(exc)
        else:
            raise AssertionError("overwrote concurrent edit")
        assert file.read_bytes() == changed
        for name in ("module", "diagnostics"):
            assert file.with_name(meta[name]).read_bytes() == original.with_name(meta[name]).read_bytes()
    reject(candidate, fixture(FINAL, True), "Only ")
    # Rehearse both packages with the real dual blades manifest and modules.
    for build in (candidate, release):
        migrate(build, original.read_bytes().replace(FORMAT.encode(), RC3.encode()), RC3)
        assert build.l0_observers()[key] == {**meta, "sdk": build.L0_SDK_VERSION}
        for trace in (False, True):
            package = build.build_l0(build.DIST_DIR, trace_entry=trace)
            assert build.L0_SDK_VERSION in package.name and package.is_file()


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Checks require Python without -O")
    with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()):
        check(Path(tmp))
    print("PASS SDK migration: direct and staged, BOM/CRLF, diagnostics, collisions, failure and release rehearsal")
