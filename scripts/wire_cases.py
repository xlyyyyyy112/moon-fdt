"""Independent FDT wire fixtures, including layout choices dtc does not emit."""
from dataclasses import dataclass, replace
from pathlib import Path
import argparse
import json
import struct
import tempfile

from interop import ROOT, run

MAGIC = 0xD00DFEED
BEGIN = 1
END_NODE = 2
PROPERTY = 3
NOP = 4
END = 9
HEADER = struct.Struct(">10I")
PAIR = struct.Struct(">2Q")


def aligned(content, width=4):
    return content + bytes((-len(content)) % width)


def word(value):
    return struct.pack(">I", value)


def begin(name):
    return word(BEGIN) + aligned(name + b"\0")


def property_record(offset, payload):
    return word(PROPERTY) + word(len(payload)) + word(offset) + aligned(payload)


def property_strings(*strings):
    return b"".join(item + b"\0" for item in strings)


@dataclass(frozen=True)
class Layout:
    structure: bytes
    strings: bytes
    reservations: tuple = ()
    leading: int = 0
    reserve_gap: int = 0
    strings_gap: int = 0
    trailing: int = 0
    boot_cpu: int = 0
    version: int = 17
    compatibility: int = 16

    def binary(self):
        reserve = b"".join(PAIR.pack(*entry) for entry in self.reservations) + PAIR.pack(0, 0)
        reserve_at = HEADER.size + self.leading
        structure_at = reserve_at + len(reserve) + self.reserve_gap
        strings_at = structure_at + len(self.structure) + self.strings_gap
        total = strings_at + len(self.strings) + self.trailing
        header = HEADER.pack(
            MAGIC, total, structure_at, strings_at, reserve_at,
            self.version, self.compatibility, self.boot_cpu,
            len(self.strings), len(self.structure),
        )
        return b"".join((
            header, bytes(self.leading), reserve, bytes(self.reserve_gap),
            self.structure, bytes(self.strings_gap), self.strings, bytes(self.trailing),
        ))


def node(properties=None, children=None):
    return {"properties": properties or {}, "children": children or {}}


def expected(root, *, boot_cpu=0, reservations=()):
    return {
        "boot_cpu": boot_cpu,
        "reservations": [
            {"address": str(address), "size": str(size)} for address, size in reservations
        ],
        "root": root,
    }


def standard_layout():
    version = property_strings(b"moon,wire", b"moon,reference")
    strings = property_strings(b"compatible", b"status", b"marker", b"extended-name")
    offsets = {name: strings.index(name) for name in (
        b"compatible", b"status", b"marker", b"name",
    )}
    structure = b"".join((
        word(NOP), begin(b""),
        property_record(offsets[b"compatible"], version),
        word(NOP), begin(b"bus@10"),
        property_record(offsets[b"status"], property_strings(b"okay")),
        property_record(offsets[b"marker"], b""),
        begin(b"child"),
        property_record(offsets[b"name"], b"\x01\x02\x03"),
        word(END_NODE), word(END_NODE), word(END_NODE), word(NOP), word(END),
    ))
    return Layout(structure, strings), expected(node(
        {"compatible": version.hex()},
        {"bus@10": node({"status": b"okay\0".hex(), "marker": ""},
                        {"child": node({"name": "010203"})})},
    ))


def put_word(data, offset, value):
    return data[:offset] + word(value) + data[offset + 4:]


def assert_tree(cli, src, tree):
    actual = json.loads(run(*cli, "inspect", src))
    if actual != tree:
        raise AssertionError(f"{src.name}\nexpected {tree}\nactual {actual}")


def positive_cases(cli, directory):
    minimal = Layout(begin(b"") + word(END_NODE) + word(END), b"")
    layout, tree = standard_layout()
    reservations = ((0x1234567890, 0x4000), (0xFFFFFFFFFFFFFFFE, 2))
    varied = replace(
        layout,
        reservations=reservations, leading=24, reserve_gap=20, strings_gap=9,
        trailing=22, boot_cpu=0xFFFFFFFF, version=19, compatibility=17,
    )
    tail = dict(tree)
    tail["boot_cpu"] = 0xFFFFFFFF
    tail["reservations"] = expected(node(), reservations=reservations)["reservations"]
    cases = (
        ("minimal", minimal.binary(), expected(node())),
        ("nop-and-string-suffix", layout.binary(), tree),
        ("padded-forward-compatible", varied.binary(), tail),
        ("bytes-after-totalsize", layout.binary() + b"outer-envelope", tree),
    )
    for name, contents, oracle in cases:
        src, roundtrip = directory / f"{name}.dtb", directory / f"{name}-canonical.dtb"
        src.write_bytes(contents)
        assert_tree(cli, src, oracle)
        run(*cli, "roundtrip", src, roundtrip)
        header = HEADER.unpack_from(roundtrip.read_bytes())
        assert header[5:7] == (17, 16), name
        assert_tree(cli, roundtrip, oracle)
    return len(cases)


def malformed_tokens():
    begin_root = begin(b"")
    body = property_record(0, b"value")
    stop = word(END_NODE)
    end = word(END)
    deep = begin(b"x") * 256
    strings = b"prop\0"
    cases = {
        "missing-root": end,
        "double-root": begin_root + stop + begin_root + stop + end,
        "unclosed-root": begin_root + end,
        "bad-name": begin_root + begin(b"bad/name") + stop + stop + end,
        "non-empty-root-name": begin(b"not-root") + stop + end,
        "repeated-property": begin_root + body + body + stop + end,
        "repeated-child": begin_root + begin(b"dup") + stop + begin(b"dup") + stop + stop + end,
        "property-after-child": begin_root + begin(b"child") + stop + body + stop + end,
        "property-outside-node": body + end,
        "invalid-property-name": begin_root + property_record(4, b"a") + stop + end,
        "unknown-token": begin_root + word(0x254) + stop + end,
        "name-offset-overflow": begin_root + property_record(0xFFFFFFFF, b"a") + stop + end,
        "property-length-overflow": begin_root + word(PROPERTY) + word(0xFFFFFFFF) + word(0) + stop + end,
        "tokens-after-end": begin_root + stop + end + word(NOP),
        "unterminated-name": word(BEGIN) + b"abcd",
        "nested-limit": begin_root + deep + stop * 257 + end,
    }
    for name, sequence in cases.items():
        yield name, Layout(sequence, strings).binary()


def negative_cases(cli, directory):
    layout, _ = standard_layout()
    payload = layout.binary()
    cases = dict(malformed_tokens())
    cases.update({
        "bad-magic": put_word(payload, 0, 0),
        "reported-size-beyond-file": put_word(payload, 4, len(payload) + 1),
        "unaligned-structure": put_word(payload, 8, 57),
        "overlapping-strings": put_word(payload, 12, 56),
        "unaligned-reservations": put_word(payload, 16, 44),
        "future-incompatible": put_word(put_word(payload, 20, 19), 24, 18),
        "truncated-last-byte": payload[:-1],
        "unbounded-structure": put_word(payload, 36, 0xFFFFFFFF),
        "missing-reservation-terminator": put_word(payload, 52, 1),
        "unterminated-property-name": Layout(
            begin(b"") + property_record(0, b"") + word(END_NODE) + word(END), b"prop",
        ).binary(),
    })
    for name, contents in cases.items():
        src, output = directory / f"{name}.dtb", directory / f"{name}-output.dtb"
        src.write_bytes(contents)
        run(*cli, "roundtrip", src, output, expected=2)
        assert not output.exists(), name
    return len(cases)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cli", type=Path, default=ROOT / "_build/js/debug/build/cmd/fdt/fdt.js")
    args = parser.parse_args()
    cli = ["node", str(args.cli.resolve())]
    with tempfile.TemporaryDirectory(prefix="moon-fdt-wire-") as temp:
        workspace = Path(temp)
        positive = positive_cases(cli, workspace)
        negative = negative_cases(cli, workspace)
    print(f"{positive} independent positive layouts and {negative} invalid blobs passed")


if __name__ == "__main__":
    main()
