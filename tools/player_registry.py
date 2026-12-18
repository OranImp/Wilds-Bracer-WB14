"""Validate the source-reviewed adapters. A manifest cannot introduce executable code."""
import csv
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
# Approvals are deliberately separate from contributor metadata. New action
# owners require a source change at the actual host entry and payment sites.
APPROVED = {
    "wp09": {"neutral": "boost", "sword": "driver", "axe": "driver"},
    "wp10": {"gesture": "boost", "spiral": "driver"},
}
# Code, tests and units require source review. JSON never supplies a module name.
# The historical engine owns its own ledger. Native adapters share the L0 ledger.
BINDINGS = {
    "wp09": dict(modules=("weapons/wp09_charge_blade",), test="binding_wp09",
                 owner="WB14", arm="baseline", audio="weapon", effect="weapon",
                 cost=100, seconds=25, hosted=True),
    "wp10": dict(modules=("player/wp10_receipts", "player/wp10_draw", "weapons/wp10_insect_glaive"),
                 test="binding_wp10", owner="L0-115", arm="off", audio="shared", effect="shared",
                 cost=200, seconds=24, hosted=False, initial=200, natural=1, combat=4, scar=50),
}
GAUNTLET = "natives/stm/art/vfx/effecteditor/player/pl_cm/pl_gauntlet/11_pl_gauntlet_"


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "Duplicate player manifest field")
    return result


def validate_bindings(adapters, root=ROOT):
    require(set(adapters) == set(BINDINGS) == set(APPROVED), "Missing player binding")
    modules = []
    for key in sorted(adapters):
        b = BINDINGS[key]
        require(re.fullmatch(r"wp(?:0[0-9]|1[0-3])", key) and key != "wp03"
                and b["hosted"] is (key == "wp09"), "Invalid player owner: "+key)
        require(b["audio"] in ("weapon", "shared", "off") and b["effect"] in ("weapon", "shared", "off")
                and b["arm"] == ("baseline" if b["hosted"] else "off"), "Invalid presentation: "+key)
        for field in ("cost", "seconds") + (() if b["hosted"] else ("initial", "natural", "combat", "scar")):
            n = b.get(field)
            require(type(n) in (int, float) and 0 <= n < 2**32 and (n > 0 or field not in ("cost", "seconds")),
                    "Invalid player units: "+key+"."+field)
        require(b.get("initial", 0) <= 3*b["cost"], "Excess initial reserve: "+key)
        require(b["modules"] and b["modules"][-1].startswith("weapons/"+key+"_"), "Missing entry: "+key)
        for module in b["modules"]:
            path = root/"src"/(module+".lua")
            require(re.fullmatch("(weapons|player)/"+key+"_[a-z0-9_]+", module)
                    and module not in modules and path.is_file() and path.resolve() == path,
                    "Duplicate, linked or missing player module: "+module)
            modules.append(module)
        test = root/"tests/player"/(b["test"]+".lua")
        require(re.fullmatch("[a-z0-9_]+", b["test"]) and test.is_file() and test.resolve() == test
                and test.read_text("utf8").strip(), "Missing player regression: "+key)
    return modules


def lua_profiles(adapters):
    lines = []
    for key in sorted(adapters):
        b = BINDINGS[key]
        fields = {name: b[name] for name in ("owner", "arm", "audio", "effect", "hosted", "cost", "seconds")}
        fields["hud"] = "catalog"
        pairs = [k+"="+json.dumps(v) for k,v in fields.items()]
        if not b["hosted"]:
            units = dict(initial=b["initial"], capacity=b["cost"]*3, cost=b["cost"], seconds=b["seconds"],
                         natural_per_second=b["natural"], combat_per_second=b["combat"], scar=b["scar"])
            pairs.append("dev={"+",".join("boost_"+k+"="+str(v) for k,v in units.items())+"}")
        lines.append("        "+key+"={"+",".join(pairs)+"},")
    return "\n".join(lines)


def load(version, root=ROOT):
    folder = root/"docs/registry"

    def read(name):
        path = folder/name
        require(path.is_file() and path.resolve() == path, "Missing or linked registry: "+name)
        return path.read_text(encoding="utf-8-sig")

    def rows(name):
        return list(csv.DictReader(read(name).splitlines()))

    manifest = json.loads(read("player_adapters.json"), object_pairs_hook=unique)
    require(isinstance(manifest, dict) and set(manifest) == {"sdk", "adapters"}
            and isinstance(manifest["adapters"], list) and manifest["sdk"] == version, "Invalid player SDK")
    weapons = rows("weapons.csv")
    require(sorted(w["key"] for w in weapons) == [f"wp{i:02}" for i in range(14)], "Expected 14 player slots")
    active = {w["key"] for w in weapons if w["status"] == "active"}
    reserved = {}
    for row in rows("resources.csv"):
        kind, ident, owner = row["kind"], row["id"], row["owner"]
        require((kind, ident) not in reserved, "Duplicate "+kind+" "+ident)
        path = row["path"].lower()
        require(re.fullmatch(r"[a-z0-9_./-]+", path) and not any(
            p in ("", ".", "..") or p.endswith(".") for p in path.split("/")), "Invalid resource path")
        if kind == "effect":
            require(".efx." in path and path.split(".efx.")[0] == ident, "Effect path mismatch")
        reserved[kind, ident] = owner

    samples = {(row["key"], row["bank"], row["motion"]) for row in rows("moves.csv")
               if row["bank"] and row["motion"] and row["evidence"].strip()}
    result = {}
    fields = {"id", "permissions", "hud", "bracer_animation", "routes", "resources", "evidence"}
    for spec in manifest["adapters"]:
        require(isinstance(spec, dict) and set(spec) == fields, "Invalid player adapter fields")
        key = spec["id"]
        require(isinstance(key, str) and key in APPROVED and key in active and key != "wp03",
                "Unapproved or reserved player adapter")
        require(key not in result, "Duplicate player owner: "+key)
        require(spec["permissions"] == ["observe", "request", "confirm"] and spec["routes"] == APPROVED[key],
                "Unreviewed player permissions or routes: "+key)
        require(spec["hud"] == "GUI025000" and spec["bracer_animation"] == "prefer_weapon",
                "Player presentation must preserve GUI025000 and prefer the weapon animation")
        resources = spec["resources"]
        require(isinstance(resources, dict) and set(resources) == {"motion", "sound", "effect"},
                "Invalid player resource groups")
        for kind, items in resources.items():
            require(isinstance(items, list), "Invalid player resources")
            seen = set()
            for ident in items:
                require((kind == "effect" and type(ident) is str) or
                        (kind != "effect" and type(ident) is int and 0 <= ident < 2**32),
                        "Invalid player resource ID")
                require(ident not in seen, "Repeated player resource")
                seen.add(ident)
                owner = reserved.get((kind, str(ident)))
                require(owner == key or (owner == "shared" and kind == "effect"),
                        "Unregistered or foreign player resource: "+str(ident))
            if kind == "effect":
                expected = {GAUNTLET+"001", GAUNTLET+"020"} if BINDINGS[key]["effect"] != "off" else set()
            else:
                expected = {int(i) for (k, i), owner in reserved.items() if k == kind and owner == key}
            require(seen == expected, "Incomplete or unexpected player "+kind+" references: "+key)
        evidence = spec["evidence"]
        require(isinstance(evidence, list) and evidence, "Missing move evidence")
        proven = set()
        for clip in evidence:
            require(isinstance(clip, dict) and set(clip) == {"bank", "motion"}
                    and all(type(n) is int and 0 <= n < 2**32 for n in clip.values()), "Invalid clip reference")
            sample = (key, str(clip["bank"]), str(clip["motion"]))
            require(sample in samples and sample not in proven and clip["bank"] in resources["motion"],
                    "Missing, duplicate or foreign move evidence: "+key)
            proven.add(sample)
        require(proven == {s for s in samples if s[0] == key}, "Incomplete move references: "+key)
        result[key] = spec
    require(set(result) == set(APPROVED), "Missing player adapter")
    return result


def lua_routes(adapters):
    # Serialize strictly whitelisted literals. Never include a user-supplied source path.
    lines = ["local routes={"]
    for key in sorted(adapters):
        routes = adapters[key]["routes"]
        require(key in APPROVED and routes == APPROVED[key], "Unreviewed player route")
        pairs = [route+"="+json.dumps(routes[route]) for route in sorted(routes)]
        lines.append("    "+key+"={"+",".join(pairs)+"},")
    return "\n".join(lines+["}"])
