"""Check the project rules that gdtoolkit does not enforce."""

import argparse
from pathlib import Path
import subprocess

from gdtoolkit.parser import parser

ROOT = Path(__file__).resolve().parents[2]
MAX_STATEMENTS = 20
# Only the logger itself may write to the console directly.
CONSOLE_REPORTERS = {
    "addons/voxel_playground/core/log.gd",
}
CONSOLE_CALLS = {
    "print", "printerr", "prints", "printt", "print_debug", "printraw", "print_rich",
    "push_error", "push_warning",
}


def project_files(pattern):
    paths = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", pattern],
        cwd=ROOT,
    ).decode().split("\0")
    return sorted({path for path in paths if path and (ROOT / path).is_file()})


def check_source(path, source):
    tree = parser.parse(source, gather_metadata=True)
    findings = []
    if not path.startswith("tests/"):
        for function in tree.find_data("func_def"):
            # Each declaration, expression, return and control statement counts
            # once. Continuation lines and literal entries are not statements.
            count = sum(str(node.data).endswith("_stmt") for node in function.iter_subtrees())
            if count > MAX_STATEMENTS:
                name = function.children[0].children[0]
                findings.append(
                    f"{path}:{function.meta.line}: {name} has {count} executable statements "
                    f"(maximum {MAX_STATEMENTS})"
                )
    if path not in CONSOLE_REPORTERS:
        for call in tree.find_data("standalone_call"):
            if str(call.children[0]) in CONSOLE_CALLS:
                findings.append(f"{path}:{call.meta.line}: use VoxelLog for runtime diagnostics")
    return findings


def main():
    arguments = argparse.ArgumentParser(description=__doc__)
    arguments.add_argument("paths", nargs="*", help="Defaults to project GDScript sources")
    args = arguments.parse_args()
    findings = []
    for path in args.paths or project_files("*.gd"):
        try:
            findings.extend(check_source(path, (ROOT / path).read_text()))
        except Exception as error:  # A source that cannot be parsed must fail the gate.
            findings.append(f"{path}: parse failed: {error}")
    for finding in findings:
        print(finding)
    print(f"Project rules: {len(findings)} finding(s)")
    return bool(findings)


if __name__ == "__main__":
    raise SystemExit(main())
