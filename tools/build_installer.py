"""Offline WB14 Windows assistant builder. No downloads or game directory writes."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile

if __package__:
    from .ref_builds import BUILDS
else:
    from ref_builds import BUILDS

ROOT = Path(__file__).resolve().parents[1]
HERE = ROOT / "tools/installer"
VERSION = "2.0.0"
MANIFEST = "manifest.json"
SETUP_VERSION = "1.2.0"
NAME = "WB14-Setup-" + SETUP_VERSION + "-win-x64"
OPTIONAL_ASC = "724b1a5ebf1cf8c2693ce9714f461f51f260a990374fd816a2435514ffd277f9"
PLAYER = "WB14-L0-" + VERSION + ".zip"
PLAYER_SIZE = 19377682
PLAYER_SHA = "3c4e358f511d55efc1bb3a218866f7474c4bcd8aa15e1ef59d28fa674fe0fe0c"
MANIFEST_SHA = "5e861fa131526e7161e9b3731bfa1fd54dbcd5f4d23c7ce505d1ed3d391f33f8"
ASC_INDEX = "b8efe8a09daaf03c38f3d5624eb84742dbe40c07e3ad3e12715e19d1fcc1dec0"
REF_TABLE = "2cb733587b5a876241b11bc0d4ee9021052862563bf0fa3d0987f018780dd2b2"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def framework_table():
    """Public release tags identify revisions. Only ref_builds approves DLL digests."""
    tags = (HERE/"ref-nightlies.txt").read_text("ascii").splitlines()
    trusted = {revision: digest for digest, (_, revision) in BUILDS.items()}
    require(len(trusted) == len(BUILDS) and trusted.keys() <= {line[6:] for line in tags},
            "Missing or duplicate trusted REFramework revision")
    data = "".join(row+" "+trusted.get(row[6:], "-")+"\n" for row in tags).encode("ascii")
    require(sha(data) == REF_TABLE, "Unexpected REFramework catalog or trust list")
    return data


def inputs(player, manifest):
    require(player.stat().st_size == PLAYER_SIZE and sha(player.read_bytes()) == PLAYER_SHA,
            "Expected the verified WB14 L0 standalone " + VERSION + " player ZIP")
    meta = manifest.read_bytes()
    require(sha(meta) == MANIFEST_SHA, "Expected original "+MANIFEST)
    m = json.loads(meta)
    require(m.get("packages") == {PLAYER: PLAYER_SHA} and m.get("version") == m.get("player_build") == VERSION,
            "Player mismatch")
    require(m.get("standalone") is True and m.get("optional_ascendance") == OPTIONAL_ASC
            and "required_ascendance" not in m and len(set(m["shared_resources"])) == 36
            and set(m["shared_resources"]) <= m["files"].keys(), "Expected standalone resources")
    with zipfile.ZipFile(player) as z:
        require(z.namelist() == sorted(m["files"]) and len(z.namelist()) == 282, "File set mismatch")
        for n in z.namelist():
            require(sha(z.read(n)) == m["files"][n], "Digest mismatch: " + n)
    asc = (HERE/"ascendance-1.20.sha256").read_bytes().replace(b"\r\n", b"\n")
    require(sha(asc) == ASC_INDEX, "Unexpected 1.20 checksum list")
    return asc


def icon():
    """Small shield motif as multi-size Windows DIBs, no external artwork."""
    sizes = (16, 24, 32, 48, 64, 128, 256)
    toc = bytearray(struct.pack("<HHH", 0, 1, len(sizes)))
    bits = bytearray()
    for s in sizes:
        bitmap = bytearray(struct.pack("<IiiHHIIiiII", 40, s, 2*s, 1, 32, 0, s*s*4, 0, 0, 0, 0))
        for j in range(s-1, -1, -1):
            for i in range(s):
                x, y = abs((i+.5)/s-.5), (j+.5)/s
                col = (0, 0, 0, 0)
                if max(0, x-.28)**2 + max(0, abs(y-.5)-.28)**2 < .20**2:
                    col = (19, 42, 57, 255)
                    if x < .32 and .17+.25*x < y < .87-.72*x:
                        col = (22, 156, 149, 255)
                        if .32 < y-.38*x < .54:
                            col = (227, 252, 247, 255)
                        if .56 < y-.38*x < .66:
                            col = (19, 42, 57, 255)
                    if x + abs(y-.29) < .12:
                        col = (250, 195, 95, 255)
                r, g, b, a = col
                bitmap.extend((b,g,r,a))
        bitmap.extend(bytes(4*((s+31)//32)*s))
        toc.extend(struct.pack("<BBBBHHII", s%256, s%256, 0, 0, 1, 32, len(bitmap), 6+16*len(sizes)+len(bits)))
        bits.extend(bitmap)
    return bytes(toc+bits)


def compile_exe(out, player, manifest, harness=None):
    asc = inputs(player, manifest)
    csc = Path(os.environ["WINDIR"])/"Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    require(csc.is_file(), "Use Windows x64 with the .NET Framework C# compiler")
    with tempfile.TemporaryDirectory() as td:
        t = Path(td)
        (t/"asc.sha256").write_bytes(asc)
        (t/"ref.txt").write_bytes(framework_table())
        (t/"wb14.ico").write_bytes(icon())
        # These copies have fixed simple names, even if the supplied path contains a comma.
        (t/"payload.zip").write_bytes(player.read_bytes())
        (t/"manifest.json").write_bytes(manifest.read_bytes())
        require(sha((t/"payload.zip").read_bytes()) == PLAYER_SHA and
                sha((t/"manifest.json").read_bytes()) == MANIFEST_SHA, "Inputs changed")
        sources = sorted(HERE.glob("*.cs"))
        flags = ["/target:winexe"]
        if harness:
            sources.append(harness)
            flags = ["/target:exe", "/define:INSTALLER_TESTS", "/main:WB14.Setup.Tests"]
        cmd = [str(csc), "/nologo", "/noconfig", "/codepage:65001", "/utf8output", "/platform:x64",
               "/optimize+", "/warnaserror+", "/debug-", "/out:"+str(out.resolve()),
               "/win32manifest:"+str(HERE/"app.manifest"), "/win32icon:wb14.ico",
               "/resource:asc.sha256,asc.sha256", "/resource:payload.zip,player.zip",
               "/resource:manifest.json,manifest.json", "/resource:ref.txt,ref.txt", *flags]
        for ref in ("System", "System.Core", "System.Drawing", "System.Windows.Forms", "System.IO.Compression",
                    "System.Web.Extensions", "System.Security"):
            cmd.append("/reference:"+ref+".dll")
        subprocess.run([*cmd, *map(str,sources)], cwd=t, check=True)


def make(player, manifest, out):
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp:
        exe = Path(temp)/"WB14-Setup.exe"
        compile_exe(exe, player, manifest)
        files = {exe.name: exe.read_bytes(),
                 "README.txt": (HERE/"README.txt").read_text("utf8").encode("utf-8-sig"),
                 "LICENSE.txt": (ROOT/"LICENSE").read_bytes()}
        files["SHA256SUMS.txt"] = "".join(f"{sha(v)}  {n}\n" for n, v in sorted(files.items())).encode("ascii")
        archive = Path(temp)/(NAME+".zip")
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
            for name, data in sorted(files.items()):
                z.writestr(name, data)
        with zipfile.ZipFile(archive) as z:
            require(z.namelist() == sorted(files) and all(z.read(n) == files[n] for n in files), "Output mismatch")
        digest = sha(archive.read_bytes())
        dest = out/digest[:12]
        dest.mkdir(exist_ok=True)
        release = {archive.name: archive.read_bytes(),
                   archive.name+".sha256": (digest+"  "+archive.name+"\n").encode("ascii")}
        for name, data in release.items():
            path = dest/name
            if path.exists():
                require(path.read_bytes()==data, "Different artifact at " + str(path))
            else:
                with path.open("xb") as stream:
                    stream.write(data)
        print("Built",dest,flush=True)
        print("Assistant ZIP",digest)
        print("Assistant EXE",sha(files[exe.name]))
        return dest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--player", type=Path, required=True)
    parser.add_argument("--manifest", type=Path)
    args = parser.parse_args()
    make(args.player, args.manifest or args.player.with_name(MANIFEST), ROOT/"dist/installer")
