"""Private WB14 HUD and forearm files from the already authenticated WB14 donor.

This module never opens the Ascendance package. Only fixed-width references to
the listed assets are redirected. The remaining paths resolve in the base game.
"""
import re
import struct

STM = "natives/stm/"
GUI = "GUI/ui020000/ui025000/ui025000.gui"
MATERIAL = "GUI/ui_material/ui020000/mat025000_0.mdf2"
UVS = "GUI/ui_texture/tex020000/uvs025000.uvs"
TEXTURES = tuple("GUI/ui_texture/tex020000/tex025000_" + suffix + ".tex"
                 for suffix in ("0_IMLM4", "MM0_IMLM4", "MM2_IMLM4", "MM3_IMLM4"))
FX = "Art/VFX/EffectEditor/Player/pl_cm/pl_gauntlet/11_pl_gauntlet_"
INPUTS = {GUI: ".850041", MATERIAL: ".45", UVS: ".8", **dict.fromkeys(TEXTURES, ".241106027"),
          **{FX + name + ".efx": ".5571972" for name in ("001", "020")}}
LINKS = {GUI: (MATERIAL, UVS, *TEXTURES), MATERIAL: (TEXTURES[1],), UVS: (TEXTURES[0],)}
COMMON = ("GUI/ui000000/ui000200/lib000200.gui", "GUI/ui_material/ui020000/mat020015_0.mdf2",
          "GUI/ui_material/ui990000/mat990001_0.mdf2", "GUI/ui_texture/tex020000/uvs029900.uvs")


def private(path):
    assert path.startswith(("GUI/", "Art/"))
    return "w14" + path[3:]


def target(path):
    return STM + private(path).lower() + INPUTS[path]


def redirect(blob, paths, copies=1):
    for path in paths:
        old = (path + "\0").encode("utf-16le")
        new = (private(path) + "\0").encode("utf-16le")
        if len(old) != len(new) or blob.count(old) != copies or new in blob:
            raise ValueError("Unexpected WB14 reference: " + path)
        blob = blob.replace(old, new)
    return blob


def validate_gui(gui, lua):
    """Read the converted WB14 GUIR, whose offsets differ from the 1.15 GUI."""
    assert gui[4:8] == b"GUIR"

    def name(pos):
        return gui[pos:pos+256].decode("utf-16le", "ignore").split("\0", 1)[0]

    start, end, count = struct.unpack_from("<3Q", gui, 40)
    assert end - start == 56 * count and count == 80
    edges = {}
    for i in range(start, end, 56):
        node, _, _, offset = struct.unpack_from("<4Q", gui, i)
        edges[node] = {}
        if offset:
            for j in range(struct.unpack_from("<I", gui, offset)[0]):
                child, _, _, pos = struct.unpack_from("<4Q", gui, offset+16+j*96)
                edges[node][name(pos)] = child
    block = lua.split("local PANEL_PATHS={")[1].split("}")[0]
    paths = dict(re.findall(r'(\w+)="(/[^"]+)"', block))
    assert len(paths) == len(set(paths.values())) == 9
    for path in [*paths.values(), "/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_Guide"]:
        node = next(iter(edges))
        for part in path.split("/")[1:]:
            assert part in edges[node], path
            node = edges[node][part]

    assert struct.unpack_from("<I", gui, 9392)[0] == 31
    parameters = {name(struct.unpack_from("<Q", gui, i)[0]): i for i in range(9408, 10896, 48)}
    for key, value in dict(Gauge_Max=600, Gauge_Current=555, Gauge_Threshold=200, Gauge_Timer=75).items():
        i = parameters[key]
        assert gui[i+28:i+32] == bytes([11, 4, 0, 0]) and struct.unpack_from("<d", gui, i+32)[0] == value
    i = parameters["State_GaugeMode"]
    assert gui[i+28:i+32] == bytes([13, 20, 0, 0])
    for state in ("ACTIVE", "BOOST", "CHARGE"):
        assert (state + "\0").encode("utf-16le") in gui


def collect(donor, prefab, lua):
    """Load exactly nine WB14 assets. Leave both original namespaces alone."""
    files = {}
    for path, suffix in INPUTS.items():
        data = donor.read(STM + path.lower() + suffix)
        files[target(path)] = redirect(data, LINKS.get(path, ()))
    assert len(files) == 9
    result = redirect(prefab, (GUI,), copies=2)
    gui = files[target(GUI)]
    validate_gui(gui, lua)
    lower = gui.decode("utf-16le", "ignore").lower()
    for path in COMMON:
        assert path.lower() in lower
    assert not re.search(r"gui/[a-z_0-9/]*025000", lower)
    return result, files
