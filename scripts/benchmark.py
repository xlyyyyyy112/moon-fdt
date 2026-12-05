"""Generate layered hardware descriptions and compare both overlay engines."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

from interop import ROOT, compile_tree, run


def source(count):
    lines = [
        "/dts-v1/;", "/ {", ' compatible = "moon,benchmark";',
        " #address-cells = <1>;", " #size-cells = <1>;",
        " bus: bus {", " #address-cells = <1>;", " #size-cells = <1>;",
    ]
    for device in range(count):
        address = device * 16
        lines.extend((
            f" device_{device}: device@{address:x} {{",
            f" reg = <{address} 16>;",
            ' compatible = "moon,device";', ' status = "disabled";', " };",
        ))
    lines.extend((" };", "};"))
    return "\n".join(lines) + "\n"


def overlay_source(count, step):
    lines = ["/dts-v1/;", "/plugin/;"]
    for device in range(0, count, step):
        lines.extend((
            f"&device_{device} {{", ' status = "okay";',
            f" sample-value = <{device + 7}>;", "};",
        ))
    return "\n".join(lines) + "\n"


def measured(command):
    start = time.perf_counter()
    run(*command)
    return (time.perf_counter() - start) * 1000


def scenario(root, cli, count, repeats, step):
    base_text = root / "base.dts"
    overlay_text = root / "overlay.dts"
    base_text.write_text(source(count), encoding="utf-8")
    overlay_text.write_text(overlay_source(count, step), encoding="utf-8")
    base = root / "base.dtb"
    overlay = root / "overlay.dtbo"
    compile_tree(base_text, base)
    compile_tree(overlay_text, overlay)
    reference_times = []
    moon_times = []
    for i in range(repeats):
        reference = root / f"reference-{i}.dtb"
        actual = root / f"moon-{i}.dtb"
        commands = [
            (reference_times, ["fdtoverlay", "-i", base, "-o", reference, overlay]),
            (moon_times, [*cli, "overlay", base, actual, overlay]),
        ]
        if i % 2:
            commands.reverse()
        for samples, command in commands:
            samples.append(measured(command))
        reference_tree = json.loads(run(*cli, "inspect", reference))
        actual_tree = json.loads(run(*cli, "inspect", actual))
        if actual_tree != reference_tree:
            raise AssertionError(f"overlay output differs for {count} nodes")
    return {
        "devices": count,
        "modified_devices": (count + step - 1) // step,
        "base_bytes": base.stat().st_size,
        "overlay_bytes": overlay.stat().st_size,
        "repeats": repeats,
        "libfdt_median_ms": round(statistics.median(reference_times), 3),
        "moonfdt_median_ms": round(statistics.median(moon_times), 3),
        "equivalent": True,
    }


def positive(argument):
    value = int(argument)
    if value < 1:
        raise argparse.ArgumentTypeError("expected a positive integer")
    return value


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sizes", nargs="+", type=positive, default=[64, 256, 1024])
    parser.add_argument("--repeats", type=positive, default=5)
    parser.add_argument("--step", type=positive, default=8)
    parser.add_argument("--report", type=Path)
    parser.add_argument(
        "--cli", type=Path, default=ROOT / "_build/js/debug/build/cmd/fdt/fdt.js"
    )
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="moon-fdt-benchmark-") as directory:
        root = Path(directory)
        results = []
        for index, size in enumerate(args.sizes):
            case = root / str(index)
            case.mkdir()
            results.append(
                scenario(case, ["node", str(args.cli.resolve())], size, args.repeats, args.step)
            )
    report = {
        "node": subprocess.check_output(["node", "--version"], text=True).strip(),
        "dtc": subprocess.check_output(["dtc", "--version"], text=True).strip(),
        "timing_scope": "end-to-end subprocess wall time including startup and file I/O",
        "scenarios": results,
    }
    output = json.dumps(report, indent=2) + "\n"
    if args.report:
        args.report.write_text(output, encoding="utf-8")
    print(output, end="")


if __name__ == "__main__":
    main()
