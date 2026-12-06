"""Independent multi-fragment fixtures checked against the C implementation."""
from dataclasses import dataclass
from pathlib import Path
import argparse
import json
import subprocess
import tempfile
import textwrap

from interop import ROOT, compile_tree, run


@dataclass(frozen=True)
class Case:
    name: str
    base: str
    overlays: tuple[str, ...]
    checks: tuple[tuple[str, str, tuple[int, ...]], ...] = ()
    rejection: bool = False


BASE = """
/dts-v1/;
/ {
    compatible = "moon,overlay-matrix";
    a: first {
        phandle = <77>;
        link = <&b>;
    };
    b: second {
        phandle = <91>;
        status = "disabled";
    };
};
"""

CASES = (
    Case(
        "direct-target-path",
        BASE,
        ("""
        /dts-v1/;
        /plugin/;
        &{/second} {
            value = <10 20 30>;
        };
        """,),
        (("/second", "value", (10, 20, 30)),),
    ),
    Case(
        "root-symbol-rewrite",
        BASE,
        ("""
        /dts-v1/;
        /plugin/;
        &{/} {
            added: extra {
                value = <1>;
            };
        };
        """, """
        /dts-v1/;
        /plugin/;
        &added {
            value = <2>;
        };
        """),
        (("/extra", "value", (2,)),),
    ),
    Case(
        "mixed-external-and-local-references",
        BASE,
        ("""
        /dts-v1/;
        /plugin/;
        &a {
            new: nested {
                first-link = <&a>;
                second-link = <&b>;
                self = <&new>;
                mixed = <&a &new &b>;
            };
        };
        """,),
        (
            ("/first/nested", "first-link", (77,)),
            ("/first/nested", "second-link", (91,)),
            ("/first/nested", "mixed", (77, 92, 91)),
        ),
    ),
    Case(
        "underscore-prefixed-hardware-node",
        BASE,
        ("""
        /dts-v1/;
        /plugin/;
        &a {
            ctrl: __controller {
                link = <&ctrl &ctrl &ctrl>;
            };
        };
        """,),
        (
            ("/first/__controller", "phandle", (92,)),
            ("/first/__controller", "link", (92, 92, 92)),
        ),
    ),
    Case(
        "same-symbol-targeted-twice",
        BASE,
        ("""
        /dts-v1/;
        /plugin/;
        &a {
            value = <1>;
        };
        &{/first} {
            value = <3>;
            extra = <4>;
        };
        """,),
        (("/first", "value", (3,)), ("/first", "extra", (4,))),
    ),
    Case(
        "unknown-symbol",
        BASE,
        ("""
        /dts-v1/;
        /plugin/;
        &missing {
            flag;
        };
        """,),
        rejection=True,
    ),
    Case(
        "unknown-path",
        BASE,
        ("""
        /dts-v1/;
        /plugin/;
        &{/does-not-exist} {
            flag;
        };
        """,),
        rejection=True,
    ),
)


def generate(directory, basename, content):
    src = directory / f"{basename}.dts"
    dtb = directory / f"{basename}.dtb"
    src.write_text(textwrap.dedent(content).lstrip(), encoding="ascii")
    compile_tree(src, dtb)
    return dtb


def run_case(cli, workspace, case):
    folder = workspace / case.name
    folder.mkdir()
    base = generate(folder, "base", case.base)
    overlays = [
        generate(folder, f"overlay-{index}", content)
        for index, content in enumerate(case.overlays)
    ]
    reference = folder / "reference.dtb"
    result = folder / "result.dtb"

    reference_run = subprocess.run(
        ["fdtoverlay", "-i", base, "-o", reference, *overlays],
        capture_output=True, text=True, timeout=30,
    )
    if case.rejection:
        if reference_run.returncode == 0:
            raise AssertionError(f"reference accepted {case.name}")
        run(*cli, "overlay", base, result, *overlays, expected=2)
        assert not result.exists(), case.name
        return

    if reference_run.returncode:
        raise AssertionError(reference_run.stderr)
    run(*cli, "overlay", base, result, *overlays)
    assert json.loads(run(*cli, "check", result)) == [], case.name
    assert json.loads(run(*cli, "inspect", reference)) == json.loads(run(*cli, "inspect", result)), case.name
    for path, property_name, expected in case.checks:
        value = json.loads(run(*cli, "get", result, path, property_name, "cells"))
        assert tuple(value) == expected, (case.name, path, property_name, value)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cli", type=Path, default=ROOT / "_build/js/debug/build/cmd/fdt/fdt.js")
    args = parser.parse_args()
    cli = ["node", str(args.cli.resolve())]
    with tempfile.TemporaryDirectory(prefix="moon-fdt-overlays-") as temp:
        workspace = Path(temp)
        for case in CASES:
            run_case(cli, workspace, case)
    print(f"{len(CASES)} additional DTC/libfdt overlay cases passed")


if __name__ == "__main__":
    main()
