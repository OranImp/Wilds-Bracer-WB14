"""Assemble private HUD, bank descriptors and forearm effects from verified inputs."""
import re
import struct

from tools import player_sparks, player_arm

STM = "natives/stm/"
# The provider descriptor is the exact WB14 prefab exercised on HUD02.
# The private catalog must not overwrite or share the same resource identity.
PROVIDER_URI = "l0_bracer115/wb_boost/hud/wb14_hud_gui025000.pfb"
PRIVATE_URI = "w14/hud_v120/wb_boost/hud/wb14_hud_gui025000.pfb"
PRIVATE_CATALOG = "w14/catalog/hud120.user"
ARM_URI = player_arm.URI
ARM_CATALOG_FILE = STM + "w14/catalog/model.user.3"
PREFAB_FILE = STM + PRIVATE_URI + ".18"
CATALOG_FILE = STM + PRIVATE_CATALOG + ".3"
PROVIDER_SHA = "266e51820cbdaff295fbf4fac654cbb86dfccaa41b44820bd6eae5e9584e9cc4"
GUI = "GUI/ui020000/ui025000/ui025000.gui"
MATERIAL = "GUI/ui_material/ui020000/mat025000_0.mdf2"
UVS = "GUI/ui_texture/tex020000/uvs025000.uvs"
TEXTURES = tuple("GUI/ui_texture/tex020000/tex025000_" + suffix + ".tex"
                 for suffix in ("0_IMLM4", "MM0_IMLM4", "MM2_IMLM4", "MM3_IMLM4"))
FX = "Art/VFX/EffectEditor/Player/pl_cm/pl_gauntlet/11_pl_gauntlet_"
INPUTS = {GUI: ".850041", MATERIAL: ".45", UVS: ".8", **dict.fromkeys(TEXTURES, ".241106027")}
BANKS = {"gauntlet": "wb14_arm_v120", "hud": "wb14_hud_v120"}
BANK_FILES = {key: STM + "sound/wwise/" + stem + ".sbnk.1.x64" for key, stem in BANKS.items()}
BANK_LISTS = {key: STM + "w14/sound/" + stem + ".user.3" for key, stem in BANKS.items()}
SPARK_INPUT = STM + FX.lower() + "000.efx.5571972"
# A new basename prevents a stale, full-screen 001/020 from satisfying a
# resource request, even if the game still has old resources cached.
SPARK_URI = "w14/VFX/EffectEditor/Player/pl_cm/pl_gauntlet/wb14_spark_arm120_"
SPARK_FILES = {k: STM + SPARK_URI.lower() + k + ".efx.5571972" for k in player_sparks.GROUPS}
LINKS = {GUI: (MATERIAL, UVS, *TEXTURES), MATERIAL: (TEXTURES[1],), UVS: (TEXTURES[0],)}
COMMON = ("GUI/ui000000/ui000200/lib000200.gui", "GUI/ui_material/ui020000/mat020015_0.mdf2",
          "GUI/ui_material/ui990000/mat990001_0.mdf2", "GUI/ui_texture/tex020000/uvs029900.uvs")


def private(path):
    assert path.startswith(("GUI/", "Art/"))
    # New, equal-width identities also for the GUI's local material/texture
    # dependencies. Do not redirect any shared retail library.
    suffix = path[3:]
    if path.startswith("GUI/"):
        suffix = suffix.replace("/ui020000/", "/ui120000/").replace("/tex020000/", "/tex120000/")
    return "w14" + suffix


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
    """Check the actual 1.20 GUIR layout and all panel paths used by the player."""
    assert len(gui) == 584112 and struct.unpack_from("<I4s", gui) == (850041, b"GUIR")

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

    start, end = struct.unpack_from("<2Q", gui, 104)
    assert (start, end) == (9400, 10896)
    # Eight-byte count, then 31 records with their name pointer at +8.
    assert struct.unpack_from("<Q", gui, start)[0] == 31 and end-start == 8+31*48
    parameters = {name(struct.unpack_from("<Q", gui, i)[0]): i for i in range(start+16, end, 48)}
    assert len(parameters) == 31
    for key, value in dict(Gauge_Max=600, Gauge_Current=555, Gauge_Threshold=200, Gauge_Timer=75).items():
        i = parameters[key]
        assert gui[i+28:i+32] == bytes([11, 4, 0, 0]) and struct.unpack_from("<d", gui, i+32)[0] == value
    i = parameters["State_GaugeMode"]
    assert gui[i+28:i+32] == bytes([13, 20, 0, 0])
    for state in ("ACTIVE", "BOOST", "CHARGE"):
        assert (state + "\0").encode("utf-16le") in gui


def private_catalog(blob):
    old, new = (path.encode("utf-16le") for path in (PROVIDER_URI, PRIVATE_URI))
    if len(new) != len(old) or blob.count(old) != 2 or new in blob:
        raise ValueError("Unexpected WB14 HUD catalog")
    return blob.replace(old, new)


def arm_catalog(blob):
    """The typed arm descriptor resolves exclusively to the WB14 model."""
    old = (PROVIDER_URI + "\0").encode("utf-16le")
    new = (ARM_URI + "\0").encode("utf-16le")
    if (len(blob) != 6208 or blob[534:632] != old or blob[5832:5930] != old
            or struct.unpack_from("<Q", blob, 64)[0] != 534
            or struct.unpack_from("<I", blob, 5828)[0] != 49
            or blob[5930:5936] != bytes(6) or struct.unpack_from("<I", blob, 5936)[0] != 39):
        raise ValueError("Unexpected WeaponEquipUseAssets descriptor")
    # The resource table holds absolute string offsets. Preserve its padding.
    # The RSZ object stream holds a counted UTF-16 string followed by a
    # four-byte aligned field. All object references here are instance IDs.
    result = (blob[:534] + new.ljust(len(old), b"\0") + blob[632:5828]
              + struct.pack("<I", len(new)//2) + new + blob[5932:])
    assert len(result) == 6196 and result.count(new) == 2 and old not in result
    assert struct.unpack_from("<I", result, 5924)[0] == 39
    return result


def media_names():
    return {target(k) for k in INPUTS} | set(BANK_FILES.values())


def resource_names():
    return (media_names() | set(BANK_LISTS.values()) | set(SPARK_FILES.values())
            | {PREFAB_FILE, CATALOG_FILE, ARM_CATALOG_FILE} | set(player_arm.layout()))


def bank_list(blob, stem):
    """Retain the WB14 single-entry RSZ layout, including its resource table."""
    old, new = (("@Sound/Wwise/" + s + ".sbnk\0").encode("utf-16le") for s in ("wb14_gauntlet", stem))
    if (len(blob) != 264 or len(old) != len(new) or blob[56:120] != old or blob[200:] != old
            or struct.unpack_from("<I", blob, 196)[0] != len(old)//2 or stem not in BANKS.values()):
        raise ValueError("Unexpected WB14 sound bank descriptor")
    return blob.replace(old, new)


def collect(donor, prefab, lua, media):
    """Keep both original provider descriptors unchanged and unreachable in standalone mode."""
    assert media.keys() == media_names()
    files = media.copy()
    template = donor.read(STM + "wb_boost/sound/wb14_gauntlet.user.3")
    for key, stem in BANKS.items():
        files[BANK_LISTS[key]] = bank_list(template, stem)
    for ident, data in player_sparks.derive(donor.read(SPARK_INPUT)).items():
        files[SPARK_FILES[ident]] = data
    assert len(files) == 14
    files[PREFAB_FILE] = redirect(prefab, (GUI,), copies=2)
    gui = files[target(GUI)]
    validate_gui(gui, lua)
    lower = gui.decode("utf-16le", "ignore").lower()
    for path in COMMON:
        assert path.lower() in lower
    assert not re.search(r"gui/[a-z_0-9/]*025000", lower)
    return files
