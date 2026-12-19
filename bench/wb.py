"""WB14 observer SDK. Run from the target checkout root."""
import argparse
import importlib.util
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def read(path):
    return path.read_text(encoding="utf-8-sig")


def load_build(root):
    require((root/"src/native2/sdk.lua").is_file() and (root/"build.py").is_file(),
            "Run from an L0 2.x checkout with the observer SDK")
    spec = importlib.util.spec_from_file_location("wb_build", root/"build.py")
    build = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(build)
    return build


def diagnostic_template(key,slug):
    return read(HERE/"diagnostics.lua.in").replace("@KEY@",key).replace("@SLUG@",slug)


def create(build, key, slug, diagnostics=False):
    root = build.WB14_ROOT
    require(re.fullmatch("[a-z][a-z0-9_]{0,39}", slug), "Use a lowercase ASCII snake_case slug")
    require(key not in build.LEGACY_KEYS and key not in build.l0_observers(), "Already registered: "+key)
    directory = root/"src/native2/weapons"
    module = f"{key}_{slug}.lua"
    meta = dict(id=key, module=module, sdk=build.L0_SDK_VERSION, hud="GUI025000", bracer_animation=False)
    if diagnostics:
        meta["diagnostics"] = key+"_diagnostics.lua"
        require(module!=meta["diagnostics"],"Diagnostics must use a separate module")

    def template(name):
        return (read(HERE/name).replace("@KEY@", key).replace("@N@", str(int(key[2:])))
                .replace("@SDK@", build.L0_SDK_VERSION).replace("@SLUG@", slug))

    paths = {directory/(key+".json"): json.dumps(meta, indent=2)+"\n",
             directory/module: template("plugin.lua.in"),
             root/"tests"/(key+".lua"): template("case.lua.in"),
             root/"docs"/(key+".md"): template("report.md.in")}
    if diagnostics:
        paths[directory/meta["diagnostics"]] = diagnostic_template(key,slug)
    require(all(p.resolve()==p and not p.exists() for p in paths), "Refusing to overwrite existing or linked files")
    for path, text in paths.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as out:
            out.write(text.encode())
        print(path.relative_to(root))


def replace_manifest(path, old, new):
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        pending = Path(tmp)/"manifest.tmp"
        pending.write_bytes(new)
        require(path.resolve()==path and path.read_bytes()==old, "Manifest changed during migration")
        pending.replace(path)


def diagnostics(build, key, dry_run):
    """Add one optional companion without changing any contributor code or examples."""
    path = build.SRC_DIR / "native2/weapons" / (key+".json")
    data = build.read_observer_manifest(path)
    build.observer_module(path,data)
    if "diagnostics" in data:
        print(key,"already uses",data["diagnostics"])
        return
    old = path.read_bytes()
    require(json.loads(old)==data, "Manifest changed during migration")
    target = path.with_name(key+"_diagnostics.lua")
    require(not target.exists() and target.resolve()==target,"Refusing to overwrite existing or linked files")
    source = diagnostic_template(key, data["module"][5:-4])
    build.check_observer_source(source,target.name)
    # Insert after the literal sdk field so existing BOM, order and whitespace survive.
    pattern = rb'("sdk"\s*:\s*"'+re.escape(build.L0_SDK_VERSION.encode())+rb'")'
    new,count = re.subn(pattern,rb'\g<1>, "diagnostics": "' + target.name.encode()+b'"',old)
    updated = {**data,"diagnostics":target.name}
    require(count==1 and json.loads(new)==updated,"Cannot safely extend SDK field")
    print(key,"+",target.name,"(preview)" if dry_run else "")
    if dry_run:
        return
    with target.open("xb") as out:
        out.write(source.encode())
    try:
        build.observer_module(path,updated)
        replace_manifest(path,old,new)
    except BaseException:
        if target.resolve()==target and target.read_bytes()==source.encode() and path.read_bytes()!=new:
            target.unlink()
        raise
    print("Review the diff and run python -B bench/wb.py check",key)


def migrate(build, key, dry_run):
    """Upgrade a compatible observer manifest. Never run the plug-in or rewrite its code."""
    path = build.SRC_DIR / "native2/weapons" / (key+".json")
    require(path.is_file() and path.resolve()==path, "Missing or linked observer manifest")
    old = path.read_bytes()
    text = old.decode("utf-8-sig")
    pairs = json.loads(text, object_pairs_hook=list)
    data = json.loads(text)
    require(isinstance(data, dict) and len(pairs)==len(data), "Invalid or duplicate manifest fields")
    source, target = data.get("sdk"), build.L0_SDK_VERSION
    require(source in (*build.OBSERVER_MIGRATIONS,target),
            "Only "+" or ".join(build.OBSERVER_MIGRATIONS)+" manifests can be migrated")
    require(source in build.DIAGNOSTIC_MANIFESTS or "diagnostics" not in data, "Legacy manifests cannot request diagnostics")
    updated = {**data, "sdk":target}
    build.observer_module(path, updated)
    if source==target:
        print(key, "already uses", target)
        return
    # Keep the contributor's formatting, BOM and line endings intact.
    pattern = rb'("sdk"\s*:\s*")'+re.escape(source.encode())+b'"'
    new, count = re.subn(pattern, rb'\g<1>'+target.encode()+b'"', old)
    require(count==1 and json.loads(new)==updated, "Cannot safely replace SDK field")
    print(key, source, "->", target, "(preview)" if dry_run else "")
    if dry_run:
        return
    replace_manifest(path,old,new)
    print("Review the diff and run python -B bench/wb.py check", key)


def check(build, key):
    from existing import literals, runtime, lua51, lua54
    root = build.WB14_ROOT
    meta = build.l0_observers().get(key)
    require(meta, "Expected an L0 2.x observer manifest for "+key)
    require((root/"docs"/(key+".md")).is_file(), "Missing integration report")
    case = read(root/"tests"/(key+".lua"))
    require("assert(" in case, "Add regression assertions")
    mocks = literals(root/"test_wb14.py", {"MOCK_HEADER","TESTS"})
    tick, marker, _ = mocks["TESTS"].partition("-- 1. Bootstrap")
    require(marker and mocks["MOCK_HEADER"].count("local wpType=10")==1, "Mock layout changed")
    header = mocks["MOCK_HEADER"].replace("local wpType=10","local wpType="+str(int(key[2:])))
    extra = read(HERE/"diagnostic_check.lua") if "diagnostics" in meta else ""
    checks = (read(HERE/"check.lua").replace("@DIAGNOSTICS@",extra).replace("@KEY@",key).replace("@SDK@",build.L0_SDK_VERSION)
              .replace("@OWN@",str(meta["bracer_animation"]).lower()).replace("@CASE@",case))
    with tempfile.TemporaryDirectory() as tmp:
        with ZipFile(build.build_l0(Path(tmp))) as z:
            source = z.read("reframework/autorun/wb14_l0_native2.lua").decode()
    require(source.count("-- OBSERVER "+key+"\n")==1, "Observer missing or duplicated in --l0 package")
    for lua in (lua51,lua54):
        rt = runtime(lua)
        rt.execute("\n".join([header,"local mod=(function()",source,"end)()",tick,checks]),name="@"+key+".lua")
        print("PASS", key, rt.lua_implementation, "packaged observer SDK", build.L0_SDK_VERSION)


def inspect_slots(build, key=None):
    """Describe compile-time capabilities without running a contributed Lua file."""
    import csv
    sys.path.insert(0, str(build.WB14_ROOT))
    from tools import player_registry
    adapters = player_registry.load(build.L0_SDK_VERSION,build.WB14_ROOT)
    player_registry.validate_bindings(adapters, build.WB14_ROOT)
    missing = player_registry.extra_assets(build.WB14_ROOT, (), inspect=True)
    observers = build.l0_observers()
    with (build.WB14_ROOT/"docs/registry/weapons.csv").open(encoding="utf-8-sig",newline="") as file:
        slots = list(csv.DictReader(file))
    inventory = {}
    for row in slots:
        wp = row["key"]
        if key and key != wp:
            continue
        plugin = observers.get(wp,{})
        role = "external_1.20" if wp=="wp03" else "trusted" if wp in adapters else "none"
        inventory[wp] = {
            "name": row["name"], "status": row["status"], "owner": row["owner"] or None,
            "observer": plugin.get("module","builtin" if wp in build.LEGACY_KEYS else None),
            "diagnostics": plugin.get("diagnostics"), "observer_writes": False,
            "binding": player_registry.BINDINGS.get(wp),
            "missing": missing.get(wp, []) if role != "none" else ["reviewed player adapter", "route evidence", "regression"],
            "player": role, "routes": adapters.get(wp,{}).get("routes",{}),
            "hud": "native" if wp=="wp03" else "GUI025000" if (plugin or wp in adapters) else None,
        }
    return {"sdk":build.L0_SDK_VERSION, "slots":inventory}


def demo(build):
    root = build.WB14_ROOT
    used = build.LEGACY_KEYS | build.l0_observers().keys()
    key = next((f"wp{i:02}" for i in range(14) if f"wp{i:02}" not in used),None)
    require(key, "No free observer slots")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        for name in ("build.py","test_wb14.py","tools/wp03_ascendance_120.lua"):
            (work/name).parent.mkdir(exist_ok=True)
            shutil.copyfile(root/name,work/name)
        shutil.copytree(root/"src",work/"src",ignore=shutil.ignore_patterns("engines"))
        sample = load_build(work)
        create(sample,key,"offline_example",diagnostics=True)
        check(sample,key)


def main():
    if not __debug__:
        raise SystemExit("Checks require Python without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest="op",required=True)
    subs.add_parser("demo")
    subs.add_parser("inspect", help="List compile-time SDK capabilities by weapon").add_argument("key",nargs="?")
    subs.add_parser("adapt").add_argument("key",choices=["wp09"])
    existing = subs.add_parser("existing",help="Regression for wp09/wp10. Use tests/check_l0_sdk.py for 1.20.")
    existing.add_argument("key",choices=["l0","wp09","wp10"],nargs="?",default="l0")
    engines = existing.add_mutually_exclusive_group()
    engines.add_argument("--release",type=Path,help="Use verified v1.2.2-test Charge Blade script")
    engines.add_argument("--generated",action="store_true",help="Use trusted local Charge Blade engine")
    for op in ("new","check","migrate","diagnostics"):
        cmd = subs.add_parser(op)
        cmd.add_argument("key")
        if op=="new":
            cmd.add_argument("slug")
            cmd.add_argument("--diagnostics",action="store_true",help="Include an independent input and pose observer")
        if op in ("migrate","diagnostics"):
            cmd.add_argument("--dry-run",action="store_true",help="Validate without writing the manifest")
    args = parser.parse_args()
    build = load_build(Path.cwd())
    if args.op=="adapt":
        from adapt import create as adapt
        adapt(build.WB14_ROOT,HERE,args.key)
    elif args.op=="existing":
        from existing import run
        run(build,args)
    elif args.op=="demo":
        demo(build)
    elif args.op=="inspect":
        require(args.key is None or re.fullmatch(r"wp(?:0[0-9]|1[0-3])",args.key),"Expected wp00..wp13")
        print(json.dumps(inspect_slots(build,args.key),ensure_ascii=False,indent=2))
    else:
        require(re.fullmatch(r"wp(?:0[0-9]|1[0-3])",args.key), "Expected wp00..wp13")
        if args.op=="new":
            create(build,args.key,args.slug,args.diagnostics)
        elif args.op=="diagnostics":
            diagnostics(build,args.key,args.dry_run)
        elif args.op=="migrate":
            try:
                migrate(build,args.key,args.dry_run)
            except (OSError, ValueError) as exc:
                raise SystemExit(f"{args.key} migration failed: {exc}") from exc
        else:
            check(build,args.key)


if __name__=="__main__":
    main()
