#!/usr/bin/env bash
# Runs the overworld at fixed camera spots and prints one perf line per spot.
# Add --perf-detail for one additional [PerfJSON] record per spot.
# Usage: tools/perf/benchmark.sh [seconds] [extra Godot user args...]
# Only compare numbers from one sitting; the first (warm-up) run is thrown away.
set -uo pipefail
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-/home/clemens/Documents/Programming/Godot/DungonFactoryProjekt/Godot_v4.8-stable_linux.x86_64}"
SECONDS_PER_SPOT="${1:-8}"
shift || true
SPOTS=(
    "cabin|--target=50,50"
    "river|--target=22,45"
    "edge|--target=78,78"
    "far|--target=50,50 --distance=50 --pitch=-50"
    "crowd|--target=50,50 --agents=500,1000"
    "storm|--target=50,50 --weather=storm"
)

detail=0
metadata=()
for argument in "$@"; do
    if [[ "$argument" == --perf-detail || "$argument" == --perf-detail=* ]]; then
        detail=1
        revision=$(git describe --always --dirty 2>/dev/null || echo unknown)
        metadata=("--session-id=$(date +%s)-$$" "--revision=$revision")
    fi
done

run_spot() {
    local name="$1" options="$2" output
    shift 2
    local -a camera
    read -r -a camera <<< "$options"
    if ! output=$("$GODOT" --path "$PWD" -- --fps-report="$SECONDS_PER_SPOT" --spot="$name" \
        "${camera[@]}" "${metadata[@]}" "$@" 2>&1); then
        echo "$name: Godot failed" >&2
        echo "$output" >&2
        return 1
    fi
    if [[ $(grep -cF '[Perf] ' <<< "$output") != 1 ]]; then
        echo "$name: expected one [Perf] line" >&2
        return 1
    fi
    if ((detail)); then
        if [[ $(grep -cF '[PerfJSON] {' <<< "$output") != 1 ]]; then
            echo "$name: expected one [PerfJSON] report" >&2
            return 1
        fi
        grep -oE '\[Perf(JSON)?\] .*' <<< "$output"
    else
        sed -n 's/^.*\[Perf\] //p' <<< "$output"
    fi
}

run_spot warmup "--target=50,50" "$@" > /dev/null || exit 1
failed=0
for entry in "${SPOTS[@]}"; do
    run_spot "${entry%%|*}" "${entry#*|}" "$@" || failed=1
done
exit "$failed"
