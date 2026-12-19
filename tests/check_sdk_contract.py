"""Check 2.x public calls and scalar copies at the actual Lua callback boundary."""
import json
from pathlib import Path
import re
import sys
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import build
import check_player as h
from bench import wb
from bench.existing import lua51, lua54, runtime
from tools import build_player, player_registry

SPEC = json.loads((ROOT/"docs/registry/sdk_2x.json").read_bytes())


def signatures(source, channel="player"):
    for name, expected in SPEC[channel].items():
        methods = re.findall(r"^\s*function api\."+name+r"\(([^)]*)\)", source, re.M)
        assert len(methods) == 1, f"{channel}.{name}: missing or duplicate method"
        actual = [arg.strip() for arg in methods[0].split(",")]
        assert actual == expected, f"{channel}.{name}: expected {expected}, got {actual}"


def schema(channel):
    common = SPEC["common"] if channel != "current" else {}
    return {**common, **SPEC[channel]}


def validate(channel, fields):
    expected = schema(channel)
    for name, spec in expected.items():
        if name not in fields and spec.endswith("?"):
            continue
        actual = fields.get(name)
        assert actual in spec.rstrip("?").split("|"), f"{channel}.{name}: expected {spec}, got {actual}"
    # Adding a field requires an explicit, reviewed schema extension.
    extra = fields.keys() - expected.keys()
    assert not extra, f"{channel}: unexpected fields {extra}"


def permissions(writes, specs):
    assert SPEC["observer_writes"] is False and all(v is False for v in writes), "observer writes"
    for key, adapter in specs.items():
        assert adapter["permissions"] == SPEC["permissions"], f"player.{key}: permissions"


def reject(fn, reason, *args):
    try:
        fn(*args)
    except AssertionError as exc:
        assert reason in str(exc), str(exc)
    else:
        raise AssertionError("undetected incompatible change: "+reason)


PROBE = """
local function contract_capture(channel, sample)
    local fields={}
    for k,v in pairs(sample) do fields[k]=type(v) end
    contract_collect(channel,fields)
end
"""


def observer(lib, source, collect):
    # Wrap the callbacks just before registration. No changes to author modules.
    marker = "mod.native2.register_observer('wp02',"
    assert source.count(marker) == 1
    probe = PROBE + """
local function wrap(name, callback)
    return function(...)
        assert(select('#',...)==contract_arity)
        local state,sample=...
        assert(type(state)=='table' and type(sample)=='table' and state~=sample)
        contract_capture(name,sample)
        return callback(...)
    end
end
observe=wrap('observer',observe)
diagnose=wrap('diagnostics',diagnose)
"""
    rt = runtime(lib)
    env = rt.globals()
    env.contract_arity = len(SPEC["callback"])
    env.contract_collect = collect
    env.scenario, env.expected_mode = "provider", "hook"
    env.capture = lambda *_: None
    env.load_observer = rt.execute("return function()\n"+source.replace(marker,probe+marker)+"\nend")
    header = h.MOCK["MOCK_HEADER"].replace("local wpType=10", "local wpType=2")
    script = (ROOT/"tests/sdk_diagnostics.lua").read_text("utf8").replace("-- TICK", h.TICK)
    gui = """
local previous_find=sdk.find_type_definition
sdk.get_native_singleton=function() return {} end
sdk.find_type_definition=function(name)
    if name=="via.SceneManager" then return {get_method=function() return true end} end
    return previous_find(name)
end
sdk.call_native_func=function()
    local gui={get_field=function() return 3 end}
    local obj={call=function() return gui end}
    local method={call=function() return obj end}
    return {get_type_definition=function() return {get_method=function() return method end} end}
end
"""
    rt.execute(header+"\n"+script.replace("local mod=load_observer()",gui+"\nlocal mod=load_observer()"))


def check(lib, source, host):
    observed = {k: set() for k in ("current", "observer", "diagnostics")}

    def collect(channel, fields):
        values = dict(fields.items())
        validate(channel, values)
        observed[channel].update(values)

    observer(lib, source, collect)
    h.case(lib, host, None, 10, "contract", PROBE + """
        assert(mod.bracer_model.claim("wp10","contract",true))
        assert(mod.bracer_model.released("wp10","contract"))
        assert(mod.bracer_model.claim("wp10","contract",false))
        assert(mod.bracer_animation.preference("wp10")=="auto")
        assert(not mod.bracer_animation.prefer("wp10","unsupported"))
        for _,id in ipairs({9,10}) do
            switch(id)
            local view=assert(mod.weapon_sdk.current("wp"..string.format("%02d",id)))
            contract_capture("current",view)
        end
    """, h.BOOT, contract_collect=collect)
    for channel, seen in observed.items():
        missing = schema(channel).keys() - seen
        assert not missing, f"{channel} fields never observed: {missing}"
    print("PASS", lib.__name__, "2.x observer, diagnostics and player fields", {k:len(v) for k,v in observed.items()})


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Checks require Python without -O")
    assert build.L0_SDK_VERSION.split(".")[0] == str(SPEC["major"])
    adapters = player_registry.load(build.L0_SDK_VERSION)
    slots = wb.inspect_slots(build)["slots"]
    permissions([s["observer_writes"] for s in slots.values()], adapters)
    api = build_player.source("player/weapon_sdk")
    signatures(api)
    claims = build_player.source("player/claims")
    prefs = build_player.source("native2/gauntlet_animation")
    signatures(claims, "bracer_model")
    signatures(prefs, "bracer_animation")
    reject(signatures, "bracer_model.claim", claims.replace("api.claim(", "api.replaced("), "bracer_model")
    reject(signatures, "bracer_animation.prefer", prefs.replace("(id,choice)", "(choice,id)"), "bracer_animation")
    reject(signatures, "player.current", api.replace("function api.current(", "function api.renamed("))
    reject(signatures, "player.settle", api.replace("settle(token,route,pay)", "settle(token,pay,route)"))
    reject(permissions, "observer writes", [True], adapters)
    reject(permissions, "permissions", [False], {"wp09": {"permissions": ["write"]}})
    fields = SPEC["current"].copy()
    reject(validate, "current.serial", "current", {**fields, "serial": "string"})
    reject(validate, "unexpected", "current", {**fields, "hunter": "userdata"})
    del fields["reserve"]
    reject(validate, "current.reserve", "current", fields)
    with tempfile.TemporaryDirectory() as folder:
        with ZipFile(build.build_l0(Path(folder), trace_entry=True)) as z:
            source = z.read("reframework/autorun/wb14_l0_native2.lua").decode()
    host = build_player.host().decode()
    for lib in (lua51, lua54):
        check(lib, source, host)
    print("PASS 9 deliberate interface breaks rejected")
