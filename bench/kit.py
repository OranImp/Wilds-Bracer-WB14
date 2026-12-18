"""WB14 contributor registry, offline data import and standalone Fluffy builds."""
import argparse
import ast
import csv
import hashlib
import importlib.util
import re
import struct
import subprocess
import sys
import zipfile
from pathlib import Path
from existing import BASELINE

ROOT = Path.cwd()
HERE = Path(__file__).resolve().parent
REG = ROOT/"docs/registry"
DIST = ROOT/"dist/bench"
sys.path.insert(0, str(ROOT))
from tools.build_motbank import parse_motbank_v4
from tools import player_registry
import build


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def clean(name):
    require(re.fullmatch(r"[a-zA-Z0-9_./-]+",name) and
            not any(n in ("",".","..") or n.endswith(".") for n in name.split("/")),
            "Unsafe archive path: "+name)
    return name.casefold()


def inventory(name, data):
    if ".motbank." in name:
        return [("motion",str(e["bank_id"])) for e in parse_motbank_v4(data)["entries"]]
    if ".sbnk." in name:
        require(data[0:4]==b"BKHD", "Check sound header: "+name)
        return [("sound",str(struct.unpack_from("<I",data,12)[0]))]
    if ".efx." in name:
        return [("effect",name.split(".efx.")[0])]
    return []


def registry():
    build.l0_observers()
    registered = player_registry.load(build.L0_SDK_VERSION, ROOT)
    player_registry.validate_bindings(registered, ROOT)
    player_registry.extra_assets(ROOT, (), inspect=True)
    declaration, = [node.value for node in ast.parse((ROOT/"build.py").read_bytes()).body
                    if isinstance(node,ast.Assign) and getattr(node.targets[0],"id","")=="WEAPON_REGISTRY"]
    require(isinstance(declaration,ast.Dict) and len(declaration.keys)==len(build.LEGACY_KEYS),
            "Duplicate or unexpected legacy registry key")
    weapons = rows(REG/"weapons.csv")
    require(sorted(w["key"] for w in weapons)==[f"wp{i:02}" for i in range(14)],"Expected 14 unique slots")
    for w in weapons:
        require(w["status"] in ("open","claimed","active","review"),"Bad status: "+w["key"])
        if w["owner"] or w["status"] in ("claimed","review"):
            require(re.fullmatch(r"@[a-zA-Z0-9-]+",w["owner"]) and w["issue"].isdigit() and w["scope"],
                    "Provide @owner, issue number and scope: "+w["key"])
    keys = {w["key"] for w in weapons}
    for attr in ("module","standalone_script","standalone_zip","code"):
        names=[clean(meta[attr]) for meta in build.WEAPON_REGISTRY.values()]
        require(len(set(names))==len(names),"Duplicate "+attr)
    for key, meta in build.WEAPON_REGISTRY.items():
        require(key in keys and build.sdk_compatible(meta.get("sdk_min")), "Incompatible SDK: "+key)
        require(meta["code"]=="Wp"+key[2:] and meta["module"].startswith("weapons/"+key+"_"),"Module owner mismatch")
        require((ROOT/"src"/meta["module"]).is_file(), "Missing module: "+key)
    reserved = {}
    paths = {}
    for r in rows(REG/"resources.csv"):
        owner,kind,ident = r["owner"],r["kind"],r["id"]
        path = clean(r["path"])
        require(owner in keys|{"shared"} and kind in {"motion","effect","sound","vfx_id"}, str(r))
        if kind=="effect":
            require(".efx." in path and ident==path.split(".efx.")[0],"Effect path mismatch "+path)
        else:
            require(re.fullmatch(r"0|[1-9][0-9]*",ident) and int(ident)<2**32, "Bad resource ID")
        require((kind,ident) not in reserved,"Duplicate "+kind+" "+ident)
        require(path not in paths or (kind=="motion" and paths[path]==(owner,kind)), "Duplicate path "+path)
        if owner not in ("shared","wp03","wp09","wp10"):
            require(path.startswith("natives/stm/wb_boost/"+owner+"/"),"Wrong owner folder "+path)
        paths[path]=(owner,kind)
        reserved[kind,ident]=(owner,path)
    return weapons,reserved


def family(name):
    if name.startswith(("natives/stm/ls_boost/","reframework/images/ls_","reframework/fonts/LongSwordBoostUI",
                        "natives/stm/sound/wwise/ls_","reframework/autorun/wb14/wp03_")):
        return "wp03"
    if name.startswith(("natives/stm/cb_boost/","reframework/images/WB14_HUD_CB/",
                        "reframework/fonts/ChargeBladeUI","natives/stm/sound/wwise/cb_",
                        "reframework/autorun/wb14/wp09_")):
        return "wp09"
    if name.startswith("natives/stm/wb_boost/wp10/"):
        return "wp10"
    return "shared"


def local_resources(key, reserved, base):
    resources = {}
    root = ROOT/"assets"/key
    require(root.resolve()==root, "Linked asset directory")
    for path in sorted(root.rglob("*")):
        require(path.resolve()==path,"Linked resource")
        if not path.is_file():
            continue
        name = path.relative_to(root).as_posix()
        rel = clean(name)
        require(rel.startswith(f"natives/stm/wb_boost/{key}/") and rel not in base and
                rel not in resources and re.search(r"\.(motbank|motlist|sbnk|efx|mesh|tex|pfb|user|mdf2|scn|vfxlist)\.\d+(\.x64)?$",rel),
                "Unapproved path or overlap: "+name)
        data = path.read_bytes()
        for item in inventory(rel,data):
            require(reserved.get(item)==(key,rel),"Unregistered or conflicting resource "+str(item))
        resources[rel]=(name,data)
    return dict(resources.values())


def pack(key, release, generated=False):
    _,reserved = registry()
    require(key in build.WEAPON_REGISTRY,"Unknown weapon")
    meta = build.WEAPON_REGISTRY[key]
    require(digest(release.read_bytes())==BASELINE,"Only original v1.2.2-test full ZIP is supported")
    files = {}
    seen = set()
    with zipfile.ZipFile(release) as z:
        for name in z.namelist():
            owner = family(name)
            if name=="modinfo.ini" or name=="reframework/autorun/wb14_all_weapons_boost.lua":
                continue
            rel=name.casefold()
            require(rel not in seen,"Duplicate base path")
            seen.add(rel)
            data=z.read(name)
            for item in inventory(rel,data):
                require(reserved.get(item)==(owner,rel),"Base registry mismatch "+str(item))
            if owner in ("shared",key):
                files[name]=data
    if meta.get("engine_src"):
        dest=meta["engine_dest"]
        if generated:
            files[dest]=meta["engine_src"].read_bytes()
        else:
            spec=importlib.util.spec_from_file_location("port",ROOT/"tools/port_ref_weapons.py")
            port=importlib.util.module_from_spec(spec)
            spec.loader.exec_module(port)
            fn=getattr(port,"refine_"+key,None)
            if fn:
                source=files[dest].decode().replace("\r\n","\n")
                changed=fn(source)
                require(source!=changed,"Empty refinement")
                files[dest]=changed.encode()
    if key not in ("wp03","wp09","wp10"):
        additions=local_resources(key,reserved,seen)
        missing={path for owner,path in reserved.values() if owner==key}-{n.casefold() for n in additions}
        require(not missing,"Declared resources missing: "+str(missing))
        files.update(additions)
    entry=meta["standalone_script"]
    require(clean(entry).startswith("reframework/autorun/wb14_") and entry.casefold() not in seen
            and entry.endswith(".lua") and entry.count("/")==2, "Invalid standalone script")
    files[entry]=build.assemble_lua([key],key,"WildsBracer_"+meta["code"]).encode()
    files["modinfo.ini"]=(f"name=WB14 {key} DEV ONLY\nversion={build.VERSION}\nauthor=WB14 contributors\n"
                          f"description=Isolated test / SDK {build.SDK_VERSION}. Disable other WB14 packages.\n").encode()
    from lupa import lua51,lua54
    lua54.LuaRuntime().compile(files[entry])
    lua51.LuaRuntime().compile(files[entry])
    if meta.get("engine_src"):
        lua54.LuaRuntime().compile(files[meta["engine_dest"]])
    DIST.mkdir(parents=True,exist_ok=True)
    temp=DIST/f"{key}.tmp"
    with zipfile.ZipFile(temp,"w") as out:
        for name,data in sorted(files.items()):
            out.writestr(zipfile.ZipInfo(name),data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=5)
    with zipfile.ZipFile(temp) as out:
        require(out.testzip() is None and set(out.namelist())==set(files),"Bad output")
    sha=digest(temp.read_bytes())
    dest=DIST/f"WB14-{key}-DEV-{sha[:12]}-Fluffy.zip"
    temp.replace(dest)
    dest.with_suffix(".sha256").write_text(sha+"  "+dest.name+"\n",encoding="ascii")
    print("PASS standalone",key,len(files),dest.name,sha)


def load_demo(path):
    names={w["name"]:w["key"] for w in registry()[0]}
    records=rows(path)
    require(records,"Empty source")
    result=[]
    for i,r in enumerate(records,1):
        key=names[r["武器"]]
        result.append([key,r["招式名"],r["动作值"],r["DEMO动作值"],"","","",f"local row {i}"])
    DIST.mkdir(parents=True,exist_ok=True)
    with (DIST/"local-demo.csv").open("w",encoding="utf8",newline="") as f:
        wr=csv.writer(f)
        wr.writerow(["key","move","base","demo","bank","motion","input","evidence"])
        wr.writerows(result)
    print(len(result),"observations",len(set(x[0] for x in result)),"weapons",digest(path.read_bytes()))


def audit():
    weapons,reserved=registry()
    samples=rows(REG/"moves.csv")
    for r in samples:
        require(r["key"] in {w["key"] for w in weapons} and r["move"] and r["evidence"],str(r))
        if r["bank"]:
            require(reserved["motion",r["bank"]][0]==r["key"] and r["motion"].isdigit(),"Motion mapping mismatch")
    require(not build.sdk_compatible("2.0.0") and not build.sdk_compatible("1.9999.0"),"SDK guard")
    observers = build.l0_observers()
    require(build.L0_SDK_VERSION==build.L0_VERSION and build.L0_SDK_VERSION.startswith("2.")
            and build.L0_SDK_VERSION != build.SDK_VERSION,
            "Separate L0 2.x from the legacy SDK")
    cases = {p.stem for p in (ROOT/"tests").glob("wp[0-9][0-9].lua")}
    require(cases == set(observers), "Observer tests and manifests must match: "+str(cases ^ set(observers)))
    for key in observers:
        subprocess.run([sys.executable,"-X","utf8","-B",str(HERE/"wb.py"),"check",key],check=True)
    print("PASS L0 SDK",build.L0_SDK_VERSION,len(observers),"new observers / compatibility SDK",build.SDK_VERSION,
          len(weapons),"slots",len(reserved),"IDs",len(samples),"move samples")


def ci_pack(key, release):
    # Fork PRs cannot provide ignored/private assets. Never claim that such a package passed.
    _, reserved=registry()
    if key not in ("wp03","wp09","wp10"):
        local_resources(key,reserved,set())
        absent=[path for owner,path in reserved.values() if owner==key and not (ROOT/"assets"/key/path).is_file()]
        if absent:
            print(f"::warning::{key} requires local asset validation. No installer built ({len(absent)} missing).")
            return
    pack(key,release)


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    op=parser.add_subparsers(dest="op",required=True)
    op.add_parser("audit")
    op.add_parser("claims")
    p=op.add_parser("pack")
    p.add_argument("key",choices=["wp09","wp10","l0"],
                   help="Only for wp09/wp10 compatibility. New observers use build.py --l0")
    p.add_argument("release",type=Path)
    p.add_argument("--generated",action="store_true")
    p.add_argument("--ci",action="store_true")
    op.add_parser("import-demo").add_argument("csv",type=Path)
    q=op.add_parser("moves")
    q.add_argument("query",nargs="?",default="")
    q.add_argument("--local",action="store_true")
    args=parser.parse_args()
    if not __debug__: raise SystemExit("Checks require Python without -O")
    if args.op=="audit":
        audit()
    elif args.op=="claims":
        for w in registry()[0]:
            print(*w.values())
    elif args.op=="import-demo":
        load_demo(args.csv)
    elif args.op=="moves":
        for row in rows(DIST/"local-demo.csv" if args.local else REG/"moves.csv"):
            if args.query.casefold() in " ".join(row.values()).casefold():
                print(" | ".join(row.values()))
    else:
        for k in (("wp09","wp10") if args.key=="l0" else [args.key]):
            if args.ci: ci_pack(k,args.release)
            else: pack(k,args.release,args.generated)
