"""Extract particle-only forearm effects from WB14's pinned 000 EFXR.

This is a closed conversion for one known resource, not a general EFX editor.
Only the two distinct continuous sparks and the one ignition spark survive.
Nothing in here loads, changes or falls back to an installed effect.
"""
from hashlib import sha256
from struct import pack, unpack_from

SOURCE_SHA = "bddb812579692fa7cb844854d034ab299b7ff53b5f5f07fe9d309ba0b251b830"
HEADER = "<4s11I"
SPARK = (3, 10, 15, 17, 34, 90, 94, 96, 105, 107, 127, 143, 242, 243)
PULSE = SPARK[:4] + (22,) + SPARK[4:]
NAMES = {b"Root": 0xfdb0c0b3, b"P_spark1": 0x270a5f41,
         b"P_spark2": 0x1e1b8919, b"P_spark_IMP": 0xb602b884}
GROUPS = {"001": (b"P_spark1", b"P_spark2"), "020": (b"P_spark_IMP",)}


def _read_nodes(data, offset, names):
    nodes = {}
    for name in names:
        head = data[offset:offset+16]
        _, key, depth, count = unpack_from("<4I", head)
        offset += 16
        blocks = {}
        for _ in range(count):
            tag, size = unpack_from("<II", data, offset)
            offset += 8
            assert tag not in blocks and 0 < size <= len(data)-offset
            blocks[tag] = data[offset:offset+size]
            offset += size
        if name in NAMES:
            assert key == NAMES[name] and depth == (1 if name == b"Root" else 2)
            layout = (134, 215) if name == b"Root" else PULSE if name == b"P_spark_IMP" else SPARK
            assert tuple(blocks) == layout
            nodes[name] = (head, blocks)
    assert nodes.keys() == NAMES.keys() and len(data)-offset == 110
    return nodes, data[offset:]


def _particle(name, blocks, blue):
    blocks = blocks.copy()
    # Type 15 ends with a length-prefixed UTF-16 joint. The EPV already
    # follows the forearm. Use the unbound form also found on 001's P_spark.
    if name != b"P_spark_IMP":
        joint = ("parts_0" + chr(name[-1]) + "_HJ_VFX\0").encode("utf-16le")
        assert blocks[15][69:] == pack("<I", len(joint)) + joint
        blocks[15] = blocks[15][:69] + pack("<IH", 2, 0)
    assert blocks[15][69:] == pack("<IH", 2, 0)
    # The impulse binds both endpoints to the warm ColorA. Remap only
    # known RGB slots to ColorB, preserving all opacity and timing data.
    for tag, at in ((34, 120), (242, 8), (242, 28)):
        raw = blocks[tag]
        if raw[at:at+3] == b"\xff\x2b\x00":
            blocks[tag] = raw[:at] + blue + raw[at+3:]
    return blocks


def derive(data):
    if sha256(data).hexdigest() != SOURCE_SHA:
        raise ValueError("Unexpected WB14 gauntlet 000")
    assert unpack_from(HEADER, data) == (b"efxr", 1, 15, 364, 1, 0, 2, 0, 0, 4, 14, 0)
    # Color names, four joint names, action name, then the node names.
    labels = data[48:90]
    action, *names, end = data[282:412].split(b"\0")
    assert action == b"ACT_Vanish" and len(names) == 15 and not end
    colors = data[412:460]
    assert colors[12:16] == b"\xff\x2b\x00\xff" and colors[36:40] == b"\0\0\xff\xff"
    blue = colors[36:39]
    colors = colors[:12] + colors[36:40] + colors[16:]
    # Skip the joint map and the entire nested vanish action, including smoke.
    offset = 460 + 4*8 + 14*2
    _, key, count, tag, size = unpack_from("<5I", data, offset)
    assert (key, count, tag) == (0x71e944a5, 1, 158)
    nodes, tail = _read_nodes(data, offset+20+size, names)
    result = {}
    for ident, children in GROUPS.items():
        group = (b"Root", *children)
        strings = labels + b"".join(name + b"\0" for name in group)
        header = pack(HEADER, b"efxr", 1, len(group), len(strings), 0, 0, 2, 0, 0, 0, len(children), 0)
        # No actions or model joints. All child joint indices are -1.
        out = bytearray(header + strings + colors + b"\xff\xff"*len(children))
        for name in group:
            head, blocks = nodes[name]
            out.extend(head)
            if name != b"Root":
                blocks = _particle(name, blocks, blue)
            for tag, raw in blocks.items():
                out.extend(pack("<II", tag, len(raw)) + raw)
        result[ident] = bytes(out) + tail
    return result
