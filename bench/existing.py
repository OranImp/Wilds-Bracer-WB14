"""Public offline coverage of current WB14 weapons. No game installation required."""
import ast
import hashlib
import runpy
from zipfile import ZipFile
from lupa import lua51, lua54

BASELINE = "39ae5c6499bdfbb690587a033cc3b86633c7cd614bf1b28e94a6c77e873ee806"


def literals(path, names):
    tree = ast.parse(path.read_bytes())
    return {n.targets[0].id: ast.literal_eval(n.value) for n in tree.body
            if isinstance(n, ast.Assign) and isinstance(n.targets[0], ast.Name)
            and n.targets[0].id in names}


def runtime(lua):
    rt = lua.LuaRuntime()
    rt.execute("package.path='';package.cpath=''")
    return rt


def run(build, args):
    root = build.WB14_ROOT
    m = literals(root/"test_wb14.py", {"MOCK_HEADER","TESTS","HOSTED_ENGINE_STUB","HOSTED_TAIL"})
    tick, marker, _ = m["TESTS"].partition("-- 1. Bootstrap")
    if not marker or m["MOCK_HEADER"].count("local wpType=10") != 1:
        raise SystemExit("Mock layout changed")
    port = (root/"tools/port_ref_weapons.py").read_text("utf8")
    bridge = port.split('bridge = """',1)[1].split('""".replace("@ID@", wid)',1)[0]
    if "function mod.wb14_pad(" not in bridge or "@ID@" not in bridge:
        raise SystemExit("Review bridge extraction")
    # The native 1.20 observer has its own suite. Never substitute a hosted LS.
    if args.key not in ("l0","wp09","wp10"):
        raise SystemExit("Use tests/check_l0_sdk.py for the native 1.20 observer")
    keys = ["wp09","wp10"] if args.key=="l0" else [args.key]
    hosted = ("wp09",)
    combined = build.assemble_lua(["wp09","wp10"],"all","WildsBracer_All")
    stub = m["HOSTED_ENGINE_STUB"]
    stub = stub[stub.index('package.loaded["wb14.wp09_engine"]'):]
    if "wp03_engine" in stub or "wp03_engine" in combined:
        raise SystemExit("Unexpected hosted Long Sword in L0 regression")
    for key in keys:
        header = m["MOCK_HEADER"].replace("local wpType=10","local wpType="+str(int(key[2:])))
        standalone = build.assemble_lua([key],key,"WildsBracer_"+build.WEAPON_REGISTRY[key]["code"])
        for lua in (lua51,lua54):
            rt = runtime(lua)
            rt.compile(combined)
            tail = m["TESTS"]
            if key!="wp10":
                tail = (tick+"\ntick(16,.12)\nlocal function bind(mod)\n"+bridge.replace("@ID@",key)
                        +"\nend;_G.WB14_HOST=mod;bind(mod.active_plugin.engine);_G.WB14_HOST=nil\n"
                        +m["HOSTED_TAIL"])
            rt.execute("\n".join([header,stub,
                       "local mod=(function()\n"+standalone+"\nend)()",tail]))
            print("PASS",key,rt.lua_implementation,"native" if key=="wp10" else "host stub + bridge")
    if not (args.release or args.generated):
        return
    if args.release:
        if hashlib.sha256(args.release.read_bytes()).hexdigest()!=BASELINE:
            raise SystemExit("Expected unmodified v1.2.2-test WB14-AllWeapons-Fluffy.zip")
        with ZipFile(args.release) as z:
            engines = {k:z.read("reframework/autorun/wb14/"+k+"_engine.lua").decode()
                       for k in hosted}
        transforms = runpy.run_path(str(root/"tools/port_ref_weapons.py"))
        for key, src in engines.items():
            refine = transforms.get("refine_"+key)
            if refine:
                updated = refine(src.replace("\r\n","\n"))
                if updated==src.replace("\r\n","\n"):
                    raise SystemExit(key+" refinement has no effect. Implement it before testing.")
                engines[key]=updated
                print("Applied",refine.__name__)
        print("Verified v1.2.2-test Charge Blade. Testing wp09/wp10 compatibility.")
    else:
        engines = {k:build.WEAPON_REGISTRY[k]["engine_src"].read_text("utf8")
                   for k in hosted}
        print("Testing locally generated engines, not the release.")
    checks = literals(root/"tools/test_p0.py",{"CHECKS"})["CHECKS"]
    # CHECKS changes weapons; always execute all initial-owner combinations.
    for wp in (9,10):
        rt = runtime(lua54)
        for name, src in engines.items():
            rt.execute("package.preload['wb14."+name+"_engine']=function(...)\n"+src+"\nend")
        header = m["MOCK_HEADER"].replace("local wpType=10",f"local wpType={wp}")
        test = root/"tests"/f"wp{wp:02}_host.lua"
        body = "local excludeHostedLS=true\n" + checks
        if test.is_file():
            anchor="tick(30,.1)"
            if body.count(anchor)!=1:
                raise SystemExit("P0 startup changed")
            body=body.replace(anchor,anchor+"\ndo\n"+test.read_text("utf8")+"\nend\n")
        rt.execute(header+"\nmod=(function()\n"+combined+"\nend)()\n"+tick+body)
        print("PASS hosted P0",wp,flush=True)
