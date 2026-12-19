"""Dual-target Fluffy builder for Wilds Bracer 14-weapon Boost framework (WB14).

Supports:
  python build.py --l0-sdk        -> independent L0 observation SDK (also --l0)
  python build.py --l0-player HUD02.zip -> player package and two-script HUD02 update
  python build.py --weapon wp10   -> WB14-Wp10-InsectGlaive-Fluffy.zip
  python build.py --all           -> WB14-AllWeapons-Fluffy.zip
  python build.py                 -> builds every registered standalone and all
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import zipfile
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent
SRC_DIR = WB14_ROOT / "src"
ASSETS_DIR = WB14_ROOT / "assets"
DIST_DIR = WB14_ROOT / "dist"
ENGINES_DIR = SRC_DIR / "weapons" / "engines"
HUD_DIR = ASSETS_DIR / "hud" / "WB14_HUD"
CB_HUD_DIR = ASSETS_DIR / "hud_cb" / "WB14_HUD_CB"
FONTS_DIR = ASSETS_DIR / "fonts"
NATIVE_SHARED_DIR = ASSETS_DIR / "native_shared"

VERSION = "1.2.2"
L0_VERSION = "2.0.0-rc.5"
# A new target must opt in. A newer release must never migrate backwards.
_OBSERVER_SOURCES = ("2.0.0-alpha.2", "2.0.0-rc.2", "2.0.0-rc.3")
OBSERVER_MIGRATIONS = {
    "2.0.0-rc.4": _OBSERVER_SOURCES,
    "2.0.0-rc.5": (*_OBSERVER_SOURCES, "2.0.0-rc.4"),
    "2.0.0": (*_OBSERVER_SOURCES, "2.0.0-rc.4", "2.0.0-rc.5"),
}[L0_VERSION]
DIAGNOSTIC_MANIFESTS = ("2.0.0-rc.3", "2.0.0-rc.4", "2.0.0-rc.5", "2.0.0")
# Only the original three modules use the 1.x SDK and the old package builder.
SDK_VERSION = "1.0.0"
L0_SDK_VERSION = L0_VERSION
LEGACY_KEYS = frozenset(("wp03", "wp09", "wp10"))


def sdk_compatible(minimum: str) -> bool:
    if not isinstance(minimum, str) or not re.fullmatch(r"(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)", minimum):
        return False
    need = tuple(map(int,minimum.split(".")))
    have = tuple(map(int,SDK_VERSION.split(".")))
    return need[0]==have[0] and need<=have


CORE_MODULES = [
    "core/native.lua",
    "core/d2d_guard.lua",
    "core/hotkey.lua",
    "core/config.lua",
    "core/motion_banks.lua",
    "core/vfx_sfx.lua",
    "core/player.lua",
    "core/diagnostics.lua",
    "core/combat_rules.lua",
    "core/presentation.lua",
    "core/weapon_host.lua",
    "core/boost_audio.lua",
    "core/gauntlet_model.lua",
    "core/command_result.lua",
    "core/input.lua",
    "core/dodge_delay.lua",
    "core/motion_player.lua",
    "boost/state.lua",
    "combat/damage.lua",
    "combat/offset.lua",
    "ui/locales.lua",
    "ui/native_hud.lua",
    "ui/hud.lua",
    "ui/menu.lua",
]

WEAPON_REGISTRY = {
    "wp03": {
        "sdk_min": "1.0.0",
        "code": "Wp03",
        "module": "weapons/wp03_long_sword.lua",
        "engine_src": ENGINES_DIR / "wp03_engine.lua",
        "engine_dest": "reframework/autorun/wb14/wp03_engine.lua",
        "asset_dir": ASSETS_DIR / "wp03",
        "standalone_zip": "WB14-Wp03-LongSword-Fluffy.zip",
        "standalone_script": "reframework/autorun/wb14_wp03_long_sword.lua",
        "mod_name": "WB14 Long Sword Boost (Wp03)",
        "description": "Wilds Bracer WB14 Wp03 Long Sword module. Requires REFramework (LooseFileLoader) + REFramework D2D.",
    },
    "wp09": {
        "sdk_min": "1.0.0",
        "code": "Wp09",
        "module": "weapons/wp09_charge_blade.lua",
        "engine_src": ENGINES_DIR / "wp09_engine.lua",
        "engine_dest": "reframework/autorun/wb14/wp09_engine.lua",
        "asset_dir": ASSETS_DIR / "wp09",
        "extra_dirs": [(CB_HUD_DIR, "reframework/images/WB14_HUD_CB")],
        "standalone_zip": "WB14-Wp09-ChargeBlade-Fluffy.zip",
        "standalone_script": "reframework/autorun/wb14_wp09_charge_blade.lua",
        "mod_name": "WB14 Charge Blade Boost (Wp09)",
        "description": "Wilds Bracer WB14 Wp09 Charge Blade module. Requires REFramework (LooseFileLoader) + REFramework D2D.",
    },
    "wp10": {
        "sdk_min": "1.0.0",
        "code": "Wp10",
        "module": "weapons/wp10_insect_glaive.lua",
        "asset_dir": ASSETS_DIR / "wp10",
        "standalone_zip": "WB14-Wp10-InsectGlaive-Fluffy.zip",
        "standalone_script": "reframework/autorun/wb14_wp10_insect_glaive.lua",
        "mod_name": "WB14 Insect Glaive Boost (Beta WpEX10)",
        "description": "Wilds Bracer WB14 Wp10 Insect Glaive Ascendance/Boost module. Requires REFramework (LooseFileLoader) + REFramework D2D.",
    },
}


def sha256(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def collect_hud_files() -> dict[str, bytes]:
    assert HUD_DIR.is_dir(), f"Missing shared HUD sprites directory: {HUD_DIR}"
    out = {}
    for p in sorted(HUD_DIR.rglob("*.png")):
        if p.is_file():
            rel = p.relative_to(HUD_DIR).as_posix()
            out[f"reframework/images/WB14_HUD/{rel}"] = p.read_bytes()
    assert len(out) == 652, f"Expected 652 shared HUD PNGs, got {len(out)}"
    return out


def assemble_lua(weapon_keys: list[str], script_tag: str, global_key: str) -> str:
    if set(weapon_keys) - LEGACY_KEYS:
        raise ValueError("New weapons require the L0 observer SDK and build.py --l0")
    parts = [
        f"-- Wilds Bracer WB14 ({script_tag}) v{VERSION}",
        f"if _G['{global_key}'] then pcall(_G['{global_key}'].shutdown) end",
        "local mod={",
        f"    SDK_VERSION='{SDK_VERSION}',",
        f"    VERSION='{VERSION}',",
        f"    GLOBAL_KEY='{global_key}',",
        f"    CONFIG_FILE='wb14_{script_tag}_config.json',",
        f"    STATUS_FILE='wb14_{script_tag}_status.json',",
        "    cfg={enabled=true,language='zh',boost_hud=true,native_hud=true,gauntlet_model=true,boost_audio=true,hud_scale=0.85,hud_x=0.5,hud_y=0.875,hud_layout_v1=true,hud_layout_v2=true,",
        "        input_buffer=0.35,boost_key=0x47,driver_key=0x5A,reset_key=0x08,",
        "        ui_toggle_key=0x78,ui_key_auto=true,ui_key_v2=true,ui_show_hint=true,ui_tab=1,",
        "        dodge_delay_scope=1,dodge_delay_ms=35,",
        "        enable_driver_chord=true,enable_driver_hotkey=true,",
        "        pad_boost_preset=1,pad_driver_preset=1,weapon_keys={},",
        "        boost_status=false,boost_focus=true,boost_prolonger=true},",
        "    DEV={boost_capacity=300,boost_cost=100,boost_seconds=25.0,",
        "        boost_damage_multiplier=1,boost_stun_rate=1,boost_wound_rate=1,",
        "        boost_parts_rate=1,boost_natural_per_second=1.0,boost_hit_points=1,",
        "        boost_hit_action_cap=2,passive_max_step_seconds=0.25},",
        "    stats={},last_log=-10,",
        "}",
        "local function initialize_runtime()",
    ]
    for rel in CORE_MODULES:
        parts.append((SRC_DIR / rel).read_text(encoding="utf-8"))
    for wk in weapon_keys:
        wmeta = WEAPON_REGISTRY[wk]
        if not sdk_compatible(wmeta.get("sdk_min")):
            raise ValueError(f"{wk} requires SDK {wmeta.get('sdk_min')}, current {SDK_VERSION}")
        parts.append((SRC_DIR / wmeta["module"]).read_text(encoding="utf-8"))
    parts.append((SRC_DIR / "lifecycle.lua").read_text(encoding="utf-8"))
    parts.append("end")
    parts.append((SRC_DIR / "core/bootstrap.lua").read_text(encoding="utf-8"))
    parts.append("initialize_bootstrap(mod,initialize_runtime)")
    parts.append("return mod")
    return "\n".join(parts) + "\n"


def build_package(weapon_keys: list[str], zip_name: str, script_path: str, mod_name: str, desc: str, script_tag: str, global_key: str) -> dict:
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    files: dict[str, bytes] = {}
    lua_src = assemble_lua(weapon_keys, script_tag, global_key)
    files[script_path] = lua_src.encode("utf-8")
    files["modinfo.ini"] = f"name={mod_name}\nversion={VERSION}\nauthor=WildsBracer\ndescription={desc}\n".encode("utf-8")
    files.update(collect_hud_files())
    assert NATIVE_SHARED_DIR.is_dir(), f"Missing native shared asset dir: {NATIVE_SHARED_DIR} (run tools/build_native_assets.py)"
    native_shared_rels: set[str] = set()
    for f in sorted(NATIVE_SHARED_DIR.rglob("*")):
        if f.is_file():
            rel = f.relative_to(NATIVE_SHARED_DIR).as_posix()
            assert rel not in files, f"Native shared asset collides with core file: {rel}"
            files[rel] = f.read_bytes()
            native_shared_rels.add(rel)
    for req in (
        "natives/stm/wb_boost/hud/wb14_hud_gui025000.pfb.18",
        "natives/stm/gui/ui020000/ui025000/ui025000.gui.850041",
        "natives/stm/wb_boost/gauntlet/wb14_gauntlet.pfb.18",
        "natives/stm/sound/wwise/wb14_gauntlet.sbnk.1.x64",
        "natives/stm/sound/wwise/wb14_hud_gui025000.sbnk.1.x64",
    ):
        assert req in native_shared_rels, f"Missing required native shared asset: {req}"
    import struct
    for stem in ("wb14_gauntlet","wb14_hud_gui025000"):
        bank=files["natives/stm/sound/wwise/"+stem+".sbnk.1.x64"]
        expected={"wb14_gauntlet":(0xd795df8e,29),"wb14_hud_gui025000":(0x339babf2,33)}[stem]
        if struct.unpack_from("<I",bank,12)[0]!=expected[0] or bank.count(bank[12:16])!=expected[1]:
            raise ValueError(f"Stale internal audio bank references in {stem}")
        raw=files["natives/stm/wb_boost/sound/"+stem+".user.3"]
        rsz=struct.unpack_from("<Q",raw,32)[0]
        a,b=struct.unpack_from("<QQ",raw,rsz+32)
        uri=("@Sound/Wwise/"+stem+".sbnk\0").encode("utf-16-le")
        assert a==b and a>=68 and (rsz+a)%16==0, "Invalid audio alignment: "+stem
        assert raw[56:rsz]==uri and raw[rsz+a:]==struct.pack("<II",1,len(uri)//2)+uri
    ttf = FONTS_DIR / "WB14UI-v1.ttf"
    ofl = FONTS_DIR / "WB14UI-OFL.txt"
    assert ttf.is_file() and ofl.is_file(), "Missing WB14UI font assets (run tools/build_ui_font.py)"
    files["reframework/fonts/WB14UI-v1.ttf"] = ttf.read_bytes()
    files["reframework/fonts/WB14UI-OFL.txt"] = ofl.read_bytes()

    for wk in weapon_keys:
        wmeta = WEAPON_REGISTRY[wk]
        if wmeta.get("engine_src"):
            esrc = wmeta["engine_src"]
            assert esrc.is_file(), f"Missing hosted engine script for {wk}: {esrc} (run tools/port_ref_weapons.py)"
            payload = esrc.read_bytes()
            assert b"function mod.wb14_pad(" in payload and b"wb14.rules.reward" in payload and b"wb14.rules.physical" in payload, "Regenerate hosted engines with tools/port_ref_weapons.py"
            if wk=="wp03":
                assert b"mod.wb14.rules.demo.wp03" in payload and b"mod.wb14.presentation.view" in payload, "Regenerate the DEMO host"
            files[wmeta["engine_dest"]] = payload
        adir = wmeta["asset_dir"]
        if adir.is_dir():
            for f in adir.rglob("*"):
                if f.is_file():
                    rel = f.relative_to(adir).as_posix()
                    assert rel not in native_shared_rels, f"Weapon {wk} asset collides with native_shared: {rel}"
                    files[rel] = f.read_bytes()
        for src_dir, dest_prefix in wmeta.get("extra_dirs", []):
            assert src_dir.is_dir(), f"Missing extra asset dir for {wk}: {src_dir}"
            for f in src_dir.rglob("*"):
                if f.is_file():
                    rel = f.relative_to(src_dir).as_posix()
                    files[f"{dest_prefix.rstrip('/')}/{rel}"] = f.read_bytes()

    dest = DIST_DIR / zip_name
    # Validate the hosted weapon banks independently of the optional L0 audio switches.
    required_banks = {
        "natives/stm/sound/wwise/ls_wb14_ex026.sbnk.1.x64": "bba216389f485ee7dabc1ccfdbfed3581ea31ed2c783a28ab5162e608212dd33",
        "natives/stm/ls_boost/sound/ls_wb14_ex026.user.3": "8519983779cc20263ad473e7a384d11eb41094072b4d994e7e0f4422b0566f10",
        "natives/stm/sound/wwise/ls_gauntlet_v1.sbnk.1.x64": "7292de30e8ba3cc9322cb7718b1281c401c85d8ed89d840528b2fefed5a35165",
        "natives/stm/sound/wwise/ls_iai_layers_v4.sbnk.1.x64": "5802afec5b575ca9dd8b03b88b4a5eb23ce9e1d907ce1cbddcd7bbe149120aa4",
        "natives/stm/sound/wwise/cb_gauntlet_dev02.sbnk.1.x64": "2bcf6b1b43f5139e4a7595fe9d65162fae2b503735ba5b144a695ee2a9016994",
        "natives/stm/sound/wwise/cb_sword_dev01.sbnk.1.x64": "c4530b322acfbbd989de8c603b0052e56db5203d072815f0851ce610f9b5f059",
        "natives/stm/sound/wwise/cb_fr_dev06.sbnk.1.x64": "6f5494ff06639e17df985b3bd8abf01c8174969e9752f0bd869d6f56c4e0f45a",
    }
    for rel,digest in required_banks.items():
        weapon = "wp03" if "/ls_" in rel else "wp09"
        if weapon in weapon_keys and hashlib.sha256(files.get(rel,b"")).hexdigest()!=digest:
            raise ValueError(f"Missing or altered hosted sound bank: {rel}")
    with zipfile.ZipFile(dest, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for rel, blob in sorted(files.items()):
            zi = zipfile.ZipInfo(rel, (2026, 12, 14, 0, 0, 0))
            z.writestr(zi, blob, compress_type=zipfile.ZIP_DEFLATED)

    with zipfile.ZipFile(dest, "r") as z:
        assert z.testzip() is None, f"Zip test failed: {dest}"
        assert {n: z.read(n) for n in z.namelist()} == files

    return {
        "zip": str(dest),
        "sha256": sha256(dest.read_bytes()),
        "zip_bytes": dest.stat().st_size,
        "file_count": len(files),
        "script_path": script_path,
        "lua_lines": len(lua_src.splitlines()),
        "weapons": weapon_keys,
    }


def build_target(weapon: str | None = None, build_all: bool = False, build_all_standalones: bool = False) -> dict:
    manifest = {}
    standalone_keys = sorted(WEAPON_REGISTRY.keys()) if build_all_standalones else ([weapon] if weapon else [])
    for wk in standalone_keys:
        assert wk in WEAPON_REGISTRY, f"Unknown weapon: {wk}"
        w = WEAPON_REGISTRY[wk]
        manifest[wk] = build_package(
            [wk],
            w["standalone_zip"],
            w["standalone_script"],
            w["mod_name"],
            w["description"],
            wk,
            f"WildsBracer_{w['code']}",
        )
    if build_all:
        keys = sorted(WEAPON_REGISTRY.keys())
        manifest["all"] = build_package(
            keys,
            "WB14-AllWeapons-Fluffy.zip",
            "reframework/autorun/wb14_all_weapons_boost.lua",
            "WB14 All-Weapons Boost Bracer (Bundle)",
            "Unified all-in-one WB14 Boost Bracer framework + implemented weapon modules. Requires REFramework (LooseFileLoader) + D2D.",
            "all",
            "WildsBracer_All",
        )

    mpath = DIST_DIR / "build_manifest.json"
    mpath.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    return manifest


def check_observer_source(source: str, name: str) -> None:
    """Catch accidental old APIs even in untested branches. This is not a Lua sandbox."""
    # Mask comments and ordinary string literals, keeping line numbers for diagnostics.
    ignored = r"""--\[(=*)\[.*?\]\1\]|--[^\n]*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"""
    code = re.sub(ignored, lambda m: "\n" * m[0].count("\n") + " ", source, flags=re.S)
    forbidden = (r"\b(?:mod|sdk|reframework|re|d2d|imgui|draw|_G|_ENV|require|load|loadstring|loadfile|dofile|"
                 r"debug|io|os|fs|json|package|thread|getfenv|setfenv|ffi|weapon_sdk|"
                 r"register_weapon|motion_player|gauntlet_model|native_hud|set_field|set_native_field|"
                 r"changeActionRequest|changeMotion|instantiate|wp03_engine)\b"
                 r"|\b(?:boost|input|hud|perf)\s*[.:\[]")
    match = re.search(forbidden, code)
    if match:
        line = code.count("\n", 0, match.start()) + 1
        raise ValueError(f"{name}:{line}: unsupported observer API {match[0]!r}. See bench/CONTRACT.md")


def read_observer_manifest(path: Path) -> dict:
    def unique(items):
        result = dict(items)
        if len(result) != len(items):
            raise ValueError(f"Duplicate observer manifest fields: {path.name}")
        return result
    if not path.is_file() or path.resolve() != path:
        raise ValueError(f"Missing or linked observer manifest: {path.name}")
    return json.loads(path.read_text("utf-8-sig"), object_pairs_hook=unique)


def observer_source(path: Path, module: str) -> Path:
    if not isinstance(module, str) or not re.fullmatch(path.stem + r"_[a-z][a-z0-9_]{0,39}\.lua", module):
        raise ValueError(f"Bad observer module name: {path.stem}")
    file = path.parent / module
    if not file.is_file() or file.resolve() != file:
        raise ValueError(f"Missing or linked observer: {module}")
    check_observer_source(file.read_text("utf-8-sig"), module)
    return file


def observer_module(path: Path, data: dict) -> Path:
    """Validate a manifest and its source together, also before a version migration."""
    directory = SRC_DIR / "native2/weapons"
    key = path.stem
    if path.parent != directory or path.resolve() != path or not re.fullmatch(r"wp(?:0[0-9]|1[0-3])", key) or key in LEGACY_KEYS:
        raise ValueError(f"Invalid or reserved observer ID: {key}")
    fields = {"id", "module", "sdk", "hud", "bracer_animation"}
    if not isinstance(data, dict) or set(data) not in (fields, fields | {"diagnostics"}) or data["id"] != key:
        raise ValueError(f"Invalid observer manifest: {path.name}")
    if data["sdk"] != L0_SDK_VERSION:
        hint = f". Run python -B bench/wb.py migrate {key}" if data["sdk"] in OBSERVER_MIGRATIONS else ""
        raise ValueError(f"Incompatible observer SDK: {key} requires {L0_SDK_VERSION}{hint}")
    if data["hud"] != "GUI025000" or type(data["bracer_animation"]) is not bool:
        raise ValueError(f"{key} requires GUI025000 and a boolean bracer_animation capability")
    observer = observer_source(path, data["module"])
    if "diagnostics" in data:
        diagnostic = observer_source(path, data["diagnostics"])
        if observer.samefile(diagnostic):
            raise ValueError(f"Diagnostics must use a separate module: {key}")
    return observer


def l0_observers() -> dict[str, dict]:
    """Discover every observer by its manifest. Reject silently ignored 1.x additions."""
    if set(WEAPON_REGISTRY) != LEGACY_KEYS:
        raise ValueError("WEAPON_REGISTRY is frozen for SDK 1.x. Migrate new weapons using bench/CONTRACT.md")
    old = {p.name for p in (SRC_DIR / "weapons").glob("*.lua")}
    if old != {Path(item["module"]).name for item in WEAPON_REGISTRY.values()}:
        raise ValueError("Unexpected legacy module. Use src/native2/weapons for new observers")
    directory = SRC_DIR / "native2/weapons"
    found = {}
    modules = set()
    for path in sorted(directory.rglob("*.json")):
        key = path.stem
        data = read_observer_manifest(path)
        file = observer_module(path, data)
        for source in ([file, directory / data["diagnostics"]] if "diagnostics" in data else [file]):
            if any(source.samefile(known) for known in modules):
                raise ValueError(f"Duplicate observer source: {source.name}")
            modules.add(source)
        found[key] = data
    if set(directory.rglob("*.lua")) != modules:
        raise ValueError("Unregistered Lua source in src/native2/weapons")
    return found


def build_l0(out: Path, *, trace_entry: bool = False) -> Path:
    """Build only the observer. No weapon engines, legacy HUD or private assets."""
    modules = (
        "core/native.lua", "core/hotkey.lua", "core/config.lua", "core/player.lua",
        "core/command_result.lua", "core/input.lua", "ui/locales.lua",
        "native2/host.lua", "../tools/wp03_ascendance_120.lua",
        "native2/ability.lua", "native2/gauntlet_animation.lua",
        "native2/boost.lua", "native2/diagnostics.lua", "native2/sdk.lua",
    )
    parts = [
        f"-- WB14 L0 {L0_VERSION} (observation only)",
        "if _G.WildsBracer_L0Native2 then return _G.WildsBracer_L0Native2 end",
        "local mod={GLOBAL_KEY='WildsBracer_L0Native2',",
        f"    VERSION='{L0_VERSION}',SDK_VERSION='{L0_SDK_VERSION}',",
        "    CONFIG_FILE='wb14_l0_native2_config.json',STATUS_FILE='wb14_l0_native2_status.json'}",
        "local function initialize_runtime()",
    ]
    parts.extend((SRC_DIR / name).read_text("utf8") for name in modules)
    if trace_entry:
        parts.append((SRC_DIR / "native2/entry_trace.lua").read_text("utf8"))
    for key, meta in l0_observers().items():
        own = "true" if meta["bracer_animation"] else "false"
        parts.extend((f"-- OBSERVER {key}", "do", "local observe=(function(mod)",
                      (SRC_DIR / "native2/weapons" / meta["module"]).read_text("utf-8-sig"), "end)()"))
        if "diagnostics" in meta:
            parts.extend((f"-- DIAGNOSTICS {key}", "local diagnose=(function(mod)",
                          (SRC_DIR / "native2/weapons" / meta["diagnostics"]).read_text("utf-8-sig"),
                          "end)()", f"assert(type(diagnose)=='function','invalid diagnostics: {key}')"))
        callback = "diagnose" if "diagnostics" in meta else "nil"
        parts.append(f"mod.native2.register_observer('{key}','{meta['sdk']}',{own},observe,{callback})\nend")
    parts.extend((SRC_DIR / f"native2/{name}.lua").read_text("utf8") for name in ("registration", "lifecycle"))
    parts.extend(("end", (SRC_DIR / "core/bootstrap.lua").read_text("utf8"),
                  "initialize_bootstrap(mod,initialize_runtime)", "return mod", ""))
    out.mkdir(exist_ok=True, parents=True)
    variant = "EntryTrace-" if trace_entry else ""
    target = out / f"WB14-L0-SDK-{variant}{L0_VERSION}.zip"
    label = "developer observer + entry hook" if trace_entry else "developer observer"
    info = (f"name=WB14 L0 SDK ({label})\nversion={L0_VERSION}\nauthor=WB14 contributors\n"
            f"description=Observer SDK {L0_SDK_VERSION}. Do not combine with other WB14 packages.\n")
    with zipfile.ZipFile(target, "w") as archive:
        archive.writestr(zipfile.ZipInfo("modinfo.ini"), info)
        archive.writestr(zipfile.ZipInfo("reframework/autorun/wb14_l0_native2.lua"), "\n".join(parts))
    return target


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--l0", "--l0-sdk", action="store_true", help="Build the L0 observation SDK only")
    ap.add_argument("--trace-entry", action="store_true", help="Separate developer SDK with an optional read-only entry counter")
    ap.add_argument("--l0-player", type=Path, metavar="ZIP", help="Build from pinned HUD02 or public v1.2.2-test resources")
    ap.add_argument("--standalone", action="store_true", help="Include WB14 shared resources and make 1.20 optional")
    ap.add_argument("--hud-template", type=Path, help="Retail wp00_eua.user.3 or verified WB14 hud.user.3 for standalone")
    ap.add_argument("--ascendance", type=Path, metavar="FMM", help="Verify the full local 1.20 FMM and derive standalone model, GUI and sound assets without caches")
    ap.add_argument("--weapon", help="Build standalone package for a specific weapon key (e.g. wp10)")
    ap.add_argument("--all", action="store_true", help="Build unified All-Weapons bundle")
    args = ap.parse_args()
    if args.trace_entry and not args.l0:
        ap.error("--trace-entry requires --l0-sdk")
    if args.l0_player:
        if args.l0 or args.weapon or args.all:
            ap.error("--l0-player is a separate target")
        from tools import build_player
        folder = build_player.make(args.l0_player, args.ascendance, template=args.hud_template, standalone=args.standalone)
        print(f"BUILT {folder}")
        for p in sorted(folder.glob("*.zip")):
            print(f"{p.name} sha256={sha256(p.read_bytes())}")
        return
    if args.ascendance or args.hud_template or args.standalone:
        ap.error("--ascendance, --hud-template and --standalone require --l0-player")
    if args.l0:
        if args.weapon or args.all:
            ap.error("--l0 is a standalone target")
        target = build_l0(DIST_DIR, trace_entry=args.trace_entry)
        print(f"BUILT {target.name} sha256={sha256(target.read_bytes())}")
        return
    if args.weapon and args.weapon not in LEGACY_KEYS:
        ap.error("New weapons use build.py --l0")
    if set(WEAPON_REGISTRY) != LEGACY_KEYS:
        ap.error("WEAPON_REGISTRY is frozen for SDK 1.x. Use bench/wb.py new")
    if not args.weapon and not args.all:
        res = build_target(None, True, True)
    else:
        res = build_target(args.weapon, args.all, False)
    for k, info in res.items():
        print(f"BUILT [{k}]: {Path(info['zip']).name} ({info['file_count']} files, {info['zip_bytes']} B, sha256={info['sha256'][:16]}...)")


if __name__ == "__main__":
    main()
