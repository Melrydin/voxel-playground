"""Capture PerfJSON and compare runs by (map size in voxels, spot, pair number)."""

import argparse
from collections import defaultdict
import csv
import json
import math
import resource
from pathlib import Path
import socket
from statistics import median
import subprocess
import sys
from time import monotonic


SCHEMA = 1
MIB = 1024**2
METADATA = (
    "schema", "seed", "scene", "backend", "device", "machine", "resolution", "map_size",
    "route", "route_seconds", "route_stress", "weather", "session_id", "revision", "spot",
    "target", "distance", "pitch", "yaw",
)
# "padding" is optional: runs from before the field existed lack it, and two of them still compare
# unless padding is the experiment (see padding_matches).
# The reported fields each experiment flag may change; every other field is held fixed.
EXPERIMENT_FIELDS = {"chunk-padding": ("padding",), "weather": ("weather",), "agents": ("agents",)}
METRICS = (
    ("P99 frame (ms)", ("frame_ms", "p99"), 1),
    ("1% low (FPS)", ("low_1_percent_fps",), 1),
    ("Meshing p50 (ms)", ("region_stats", "meshing_ms", "p50"), 1),
    ("Meshing p95 (ms)", ("region_stats", "meshing_ms", "p95"), 1),
    ("First full view (ms)", ("first_visible_ms",), 1),
    ("Reload (ms)", ("reload_ms",), 1),
    ("Peak RSS (MiB)", ("peak_rss_kib",), 1024),
    ("Scope peak (MiB)", ("scope_peak_kib",), 1024),
    ("Video memory (MiB)", ("vram",), MIB),
    ("Missing visible regions (max)", ("missing_visible_max",), 1),
)


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def ratio(candidate: float, baseline: float) -> float | None:
    if not number(candidate) or not number(baseline) or candidate < 0 or baseline <= 0:
        return None
    result = candidate / baseline
    return result if math.isfinite(result) else None


def get_value(row, path):
    for field in path:
        row = row.get(field) if isinstance(row, dict) else None
    return row


def valid_metadata(row):
    strings = ("scene", "backend", "device", "machine", "weather", "session_id", "revision", "spot")
    counts = ("sheep", "villagers")
    if type(row.get("schema")) is not int or row["schema"] != SCHEMA or not all(key in row for key in METADATA):
        return False
    if not all(isinstance(row[key], str) and row[key].strip() for key in strings):
        return False
    if "padding" in row and not (isinstance(row["padding"], str) and row["padding"].strip()):
        return False
    if not all(number(row[key]) for key in ("seed", "map_size", "distance", "pitch", "yaw")):
        return False
    for key in ("target", "resolution"):
        values = row[key]
        if not isinstance(values, list) or len(values) != 2 or not all(map(number, values)):
            return False
    if min(row["resolution"]) <= 0 or row["map_size"] <= 0:
        return False
    if not all(number(get_value(row, ("agents", key))) and row["agents"][key] >= 0 for key in counts):
        return False
    if row["route"] == "static":
        route_valid = row["route_seconds"] is None and row["route_stress"] is None
    else:
        route_valid = (
            row["route"] in ("stream", "bounded") and type(row["route_stress"]) is bool
            and number(row["route_seconds"]) and row["route_seconds"] > 0
        )
    return route_valid and isinstance(row.get("settings"), dict)


def padding_matches(a: dict, b: dict, experiment: str | None) -> bool:
    paddings = (a.get("padding"), b.get("padding"))
    if experiment != "chunk-padding":
        return paddings[0] == paddings[1]
    if None in paddings or paddings[0] == paddings[1]:
        return False
    # An explicitly requested mode must be the one the run really used.
    return all(row["settings"].get("chunk-padding", row["padding"]) == row["padding"] for row in (a, b))


def compatible(a: dict, b: dict, experiment: str | None = None) -> bool:
    if not valid_metadata(a) or not valid_metadata(b):
        return False
    varying = EXPERIMENT_FIELDS.get(experiment, ())
    if any(a[key] != b[key] for key in METADATA if key not in varying):
        return False
    if not padding_matches(a, b, experiment):
        return False
    if "agents" not in varying and any(a["agents"][key] != b["agents"][key] for key in ("sheep", "villagers")):
        return False
    settings_a, settings_b = a["settings"], b["settings"]
    changes = {key for key in settings_a.keys() | settings_b.keys() if settings_a.get(key) != settings_b.get(key)}
    return changes == ({experiment} if experiment is not None else set())


def run_status(rows):
    if not rows:
        return "missing"
    if len(rows) > 1:
        return "duplicate"
    return rows[0]["status"]


def paired_summary(values):
    ratios = [value for candidate, baseline in values if (value := ratio(candidate, baseline)) is not None]
    if not ratios:
        return None, None, None, 0
    return median(ratios), min(ratios), max(ratios), len(ratios)


def measure(path, command):
    start = monotonic()
    status = subprocess.run(command, check=False).returncode
    usage = resource.getrusage(resource.RUSAGE_CHILDREN)
    path.write_text(str(usage.ru_maxrss))
    path.with_suffix(".seconds").write_text(f"{monotonic() - start:.3f}")
    # The scope limit covers more than the Godot process's own RSS.
    group = Path("/proc/self/cgroup").read_text().split("0::", 1)[1].strip()
    peak = Path("/sys/fs/cgroup") / group.lstrip("/") / "memory.peak"
    path.with_suffix(".scope").write_text(str(int(peak.read_text()) // 1024))
    return status if status >= 0 else 128 - status


def log_records(path):
    lines = path.read_text(errors="replace").splitlines()
    reports = [line.split("[PerfJSON] ", 1)[1] for line in lines if "[PerfJSON] " in line]
    perf_count = sum("[Perf] " in line and line.startswith("[INFO] ") for line in lines)
    device = next((line for line in lines if " - Using Device #" in line), "")
    return reports, perf_count, device


def capture(args):
    prefix = args.prefix
    row = {"pair": args.pair, "spot": args.spot, "map_size": args.size, "log": prefix.name + ".log"}
    if args.exit_code:
        return row | {"status": "crashed", "reason": f"exit {args.exit_code}"}
    reports, perf_count, device = log_records(prefix.with_suffix(".log"))
    if len(reports) > 1 or perf_count > 1:
        return row | {"status": "duplicate", "reason": "multiple perf reports"}
    if not reports or not perf_count:
        return row | {"status": "missing", "reason": "no complete perf report"}
    detail = json.loads(reports[0])
    if not isinstance(detail, dict) or detail.get("spot") != args.spot or detail.get("map_size") != args.size:
        return row | {"status": "invalid", "reason": "unexpected spot or map size in PerfJSON"}
    with prefix.with_suffix(".csv").open(newline="") as trace:
        missing = max((int(frame["missing_visible"]) for frame in csv.DictReader(trace)), default=None)
    settings = {}
    for option in args.settings:
        key, _, value = option.removeprefix("--").partition("=")
        if key:
            settings[key] = value
    report = detail | row | {
        "scene": args.scene, "machine": socket.gethostname(), "device": device,
        "route": detail.get("route"), "route_stress": detail.get("route_stress"),
        "route_seconds": detail.get("route_seconds"), "settings": settings,
        "peak_rss_kib": int(prefix.with_suffix(".rss").read_text().strip()),
        "missing_visible_max": missing, "status": "ok",
    }
    for extension, field, convert in (
        (".scope", "scope_peak_kib", int), (".seconds", "wall_seconds", float),
    ):
        measurement = prefix.with_suffix(extension)
        if measurement.is_file():
            report[field] = convert(measurement.read_text().strip())
    if not valid_metadata(report):
        return report | {"status": "invalid", "reason": "incomplete or unsupported metadata"}
    return report


def record(args):
    try:
        row = capture(args)
    except (OSError, ValueError, KeyError) as error:
        row = {
            "pair": args.pair, "spot": args.spot, "map_size": args.size,
            "status": "invalid", "reason": str(error),
        }
    print(json.dumps(row, allow_nan=False))
    return row["status"] == "ok"


def read_variant(directory):
    expected = set()
    for line in (directory / "expected.tsv").read_text().splitlines():
        size, spot, pair = line.split("\t")
        expected.add((int(size), spot, int(pair)))
    rows = defaultdict(list)
    for line in (directory / "runs.jsonl").read_text().splitlines():
        row = json.loads(line)
        rows[row["map_size"], row["spot"], row["pair"]].append(row)
    return expected, rows


def skip_remaining(args):
    for directory in sorted(args.directory.iterdir()):
        if not (directory / "expected.tsv").is_file():
            continue
        expected, rows = read_variant(directory)
        with (directory / "runs.jsonl").open("a") as output:
            for size, spot, pair in sorted(expected - rows.keys()):
                row = {"pair": pair, "spot": spot, "map_size": size, "status": "skipped", "reason": args.reason}
                output.write(json.dumps(row) + "\n")
    return True


def show(value):
    return "—" if not number(value) or value < 0 else f"{value:.4f}".rstrip("0").rstrip(".")


def map_label(voxels):
    return f"{voxels * 0.05:g} m ({voxels} voxels)"


def metric(row, path, scale):
    value = get_value(row, path)
    return value / scale if number(value) and value >= 0 else None


def variant_report(directory, expected, rows):
    lines = [
        f"# {directory.name}", "",
        "| Map | Spot | Route | Pair | " + " | ".join(name for name, _, _ in METRICS) + " |",
        "|---|---|---|---|" + "---:|" * len(METRICS),
    ]
    problems = []
    for size, spot, pair in sorted(expected | rows.keys()):
        key = (size, spot, pair)
        entries = rows.get(key, [])
        status = run_status(entries)
        if key not in expected:
            status = "unexpected"
        if status != "ok":
            reason = entries[0].get("reason") if len(entries) == 1 else None
            problems.append(f"- {status}: {map_label(size)}, {spot}, pair {pair}" + (f" ({reason})" if reason else ""))
        elif pair > 0:
            row = entries[0]
            route = row["route"] + (" (stress)" if row["route_stress"] else "")
            values = [show(metric(row, path, scale)) for _, path, scale in METRICS]
            lines.append("| " + " | ".join([map_label(size), spot, route, str(pair), *values]) + " |")
    lines += ["", "Pair 0 is warm-up and excluded. A dash means the metric was unavailable.", ""]
    lines += problems
    (directory / "report.md").write_text("\n".join(lines) + "\n")
    return problems


def compare(expected, baseline, candidate, experiment):
    groups = defaultdict(list)
    problems = []
    anchor = None
    for size, spot, pair in sorted(expected):
        if pair == 0:
            continue
        key = (size, spot, pair)
        group = groups[size, spot]
        if run_status(baseline.get(key, [])) != "ok" or run_status(candidate.get(key, [])) != "ok":
            continue
        a, b = baseline[key][0], candidate[key][0]
        if compatible(a, b, experiment):
            identity = (a["session_id"], a["machine"])
            consistent = not group or (compatible(group[0][0], a) and compatible(group[0][1], b))
            if consistent and (anchor is None or identity == anchor):
                group.append((a, b))
                anchor = identity
                continue
        problems.append(f"- incompatible: {map_label(size)}, {spot}, pair {pair}")
    return groups, problems


def comparison_table(groups):
    lines = [
        "| Map | Spot | Metric | Baseline median | Candidate median | Median B/A | Min–max B/A | Pairs |",
        "|---|---|---|---:|---:|---:|---:|---:|",
    ]
    for (size, spot), pairs in groups.items():
        for name, path, scale in METRICS:
            values = [(metric(b, path, scale), metric(a, path, scale)) for a, b in pairs]
            numerator = [b for b, a in values if b is not None and a is not None]
            denominator = [a for b, a in values if b is not None and a is not None]
            middle, low, high, count = paired_summary(values)
            spread = f"{show(low)}–{show(high)}" if count else "—"
            cells = [
                map_label(size), spot, name, show(median(denominator) if denominator else None),
                show(median(numerator) if numerator else None), show(middle), spread, str(count),
            ]
            lines.append("| " + " | ".join(cells) + " |")
    return lines


def report(args):
    root = args.directory
    expected, baseline = read_variant(root / "baseline")
    problems = variant_report(root / "baseline", expected, baseline)
    if args.experiment is None and not (root / "candidate").is_dir():
        return not problems
    other_expected, candidate = read_variant(root / "candidate")
    other_problems = variant_report(root / "candidate", other_expected, candidate)
    groups, mismatches = compare(expected | other_expected, baseline, candidate, args.experiment)
    lines = ["# Paired benchmark", "", f"Experiment: `{args.experiment or 'none'}`.", ""]
    lines += comparison_table(groups)
    lines += ["", "The pair count for each metric includes ratios with both values and a positive baseline.",
              "Time ratios below 1 indicate shorter times.",
              "The baseline and candidate reports list missing, duplicate, crashed and skipped runs.", ""]
    for label, issues in (("Baseline runs", problems), ("Candidate runs", other_problems),
                          ("Pair compatibility", mismatches)):
        if issues:
            lines += [f"## {label}", "", *issues, ""]
    (root / "comparison.md").write_text("\n".join(lines) + "\n")
    return not (problems or other_problems or mismatches or expected != other_expected)


def level_peaks(rows, size):
    samples = [entries[0] for (map_size, _, pair), entries in rows.items()
               if map_size == size and pair > 0 and run_status(entries) == "ok"]
    if not samples or any(sample.get("first_visible_ms") is None for sample in samples):
        raise ValueError(f"{map_label(size)}: no complete first-view measurement")
    peak = max(max(sample["peak_rss_kib"], sample.get("scope_peak_kib", 0)) for sample in samples)
    return peak, max(sample["first_visible_ms"] for sample in samples)


def ladder(args):
    for directory in sorted(args.directory.iterdir()):
        if not (directory / "expected.tsv").is_file():
            continue
        _, rows = read_variant(directory)
        rss, load = level_peaks(rows, args.size)
        forecast = rss
        if args.previous and args.next_size:
            previous_rss, _ = level_peaks(rows, args.previous)
            growth = max(0, rss - previous_rss)
            forecast += growth * (args.next_size - args.size) / (args.size - args.previous)
        print(f"{directory.name} {map_label(args.size)}: peak memory {rss / 1024:.0f} MiB, first full view {load} ms")
        # Leave 1 GiB of headroom under the hard cap. Extrapolate the last slope across the next step.
        if forecast >= 5 * MIB or load >= 120_000:
            print(f"Ladder stopped: memory forecast {forecast / 1024:.0f} MiB, first view {load} ms", file=sys.stderr)
            return False
    return True


def main():
    if sys.argv[1:2] == ["measure"]:
        return measure(Path(sys.argv[2]), sys.argv[3:])
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    capture_parser = commands.add_parser("record")
    capture_parser.add_argument("prefix", type=Path)
    capture_parser.add_argument("pair", type=int)
    capture_parser.add_argument("spot")
    capture_parser.add_argument("size", type=int)
    capture_parser.add_argument("exit_code", type=int)
    capture_parser.add_argument("scene")
    capture_parser.add_argument("settings", nargs=argparse.REMAINDER)
    skip_parser = commands.add_parser("skip-remaining")
    skip_parser.add_argument("directory", type=Path)
    skip_parser.add_argument("reason")
    report_parser = commands.add_parser("report")
    report_parser.add_argument("directory", type=Path)
    report_parser.add_argument("--experiment")
    ladder_parser = commands.add_parser("ladder")
    ladder_parser.add_argument("directory", type=Path)
    ladder_parser.add_argument("previous", type=int)
    ladder_parser.add_argument("size", type=int)
    ladder_parser.add_argument("next_size", type=int)
    args = parser.parse_args()
    actions = {"record": record, "skip-remaining": skip_remaining, "report": report, "ladder": ladder}
    try:
        return 0 if actions[args.command](args) else 1
    except (OSError, ValueError, KeyError) as error:
        print(f"{args.command}: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
