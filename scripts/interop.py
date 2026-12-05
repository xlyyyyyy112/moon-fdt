"""Compare MoonFDT against Devicetree Compiler and libfdt."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def run(*args, expected=0):
    result = subprocess.run(
        list(map(str, args)), capture_output=True, text=True, timeout=30
    )
    if result.returncode != expected:
        raise AssertionError(
            f"{args}: expected {expected}, got {result.returncode}\n"
            f"{result.stdout}\n{result.stderr}"
        )
    return result.stdout.strip()


def compile_tree(source, target):
    run("dtc", "-@", "-I", "dts", "-O", "dtb", "-o", target, source)


def compare(cli, left, right):
    first = json.loads(run(*cli, "inspect", left))
    second = json.loads(run(*cli, "inspect", right))
    assert first == second, run(*cli, "diff", left, right)


def roundtrip(cli, source, root):
    roundtripped = root / "roundtrip.dtb"
    oracle = root / "oracle-copy.dtb"
    run(*cli, "roundtrip", source, roundtripped)
    run("dtc", "-I", "dtb", "-O", "dtb", "-o", oracle, roundtripped)
    compare(cli, source, oracle)
    assert run("fdtget", "-t", "s", oracle, "/", "compatible")
    dts = root / "exported.dts"
    dts.write_text(run(*cli, "dts", source) + "\n", encoding="utf-8")
    rebuilt = root / "exported.dtb"
    cpu = json.loads(run(*cli, "inspect", source))["boot_cpu"]
    run("dtc", "-I", "dts", "-O", "dtb", "-b", cpu, "-o", rebuilt, dts)
    compare(cli, source, rebuilt)


def test_overlays(cli, root):
    inputs = {}
    for name in ("base", "first", "second"):
        target = root / (name + ".dtb")
        compile_tree(ROOT / "tests" / "fixtures" / (name + ".dts"), target)
        inputs[name] = target

    base, first, second = (inputs[name] for name in ("base", "first", "second"))
    roundtrip(cli, base, root)
    oracle = root / "oracle.dtb"
    output = root / "output.dtb"
    run("fdtoverlay", "-i", base, "-o", oracle, first, second)
    run(*cli, "overlay", base, output, first, second)
    compare(cli, oracle, output)
    assert run("fdtget", "-t", "u", output, "/bus/sensor@20", "threshold") == "42"
    patch = root / "patch.json"
    patch.write_text(run(*cli, "diff", base, output), encoding="utf-8")
    changes = json.loads(patch.read_text(encoding="utf-8"))
    replayed = root / "replayed.dtb"
    run(*cli, "apply", base, patch, replayed)
    compare(cli, output, replayed)
    assert json.loads(run(*cli, "check", output)) == []
    rules = ROOT / "tests" / "fixtures" / "contract.json"
    assert json.loads(run(*cli, "verify", output, rules)) == []
    assert json.loads(run(*cli, "verify", base, rules, expected=2))
    snapshot = root / "snapshot.json"
    snapshot.write_text(run(*cli, "inspect", output), encoding="utf-8")
    imported = root / "imported.dtb"
    run(*cli, "import", snapshot, imported)
    compare(cli, output, imported)
    assert any(
        item["kind"] == "modified" and item["path"] == "/bus/controller@10"
        and item["property"] == "status" for item in changes
    )
    assert json.loads(run(*cli, "get", output, "/bus/sensor@20", "threshold", "cells")) == [42]
    assert json.loads(run(*cli, "get", output, "/", "compatible", "strings")) == ["moon,fdt-test"]

    unrecoverable = root / "no-output.dtb"
    run(*cli, "overlay", base, unrecoverable, second, expected=2)
    assert not unrecoverable.exists()
    original = output.read_bytes()
    run(*cli, "roundtrip", base, output, expected=2)
    assert output.read_bytes() == original
    truncated = root / "truncated.dtb"
    truncated.write_bytes(base.read_bytes()[:-1])
    run(*cli, "inspect", truncated, expected=2)


def test_qemu(cli, root):
    # Dump QEMU's generated hardware configuration without starting a guest.
    source = root / "qemu.dtb"
    run("qemu-system-riscv64", "-machine", f"virt,dumpdtb={source}", "-m", "128M")
    roundtrip(cli, source, root)
    print("QEMU virt DTB round-trip passed")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cli", default=ROOT / "_build/js/debug/build/cmd/fdt/fdt.js", type=Path)
    parser.add_argument("--qemu", action="store_true")
    args = parser.parse_args()
    cli = [os.environ.get("NODE", "node"), str(args.cli.resolve())]
    for tool in ("dtc", "fdtoverlay", "fdtget"):
        if not shutil.which(tool):
            parser.error(f"missing {tool}")
    with tempfile.TemporaryDirectory(prefix="moon-fdt-") as tmp:
        root = Path(tmp)
        test_overlays(cli, root)
        print("DTC round-trip, chained overlays, CLI queries and negative cases passed")
        if args.qemu:
            fixture = root / "qemu"
            fixture.mkdir()
            test_qemu(cli, fixture)


if __name__ == "__main__":
    main()
