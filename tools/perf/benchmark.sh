#!/usr/bin/env bash
# Runs the overworld at fixed camera spots and prints one perf line per spot.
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

run_spot() {
    local name="$1" options="$2"
    shift 2
    # shellcheck disable=SC2086
    "$GODOT" --path "$PWD" -- --fps-report="$SECONDS_PER_SPOT" --spot="$name" $options "$@" 2>&1 \
        | grep -o '\[Perf\].*'
}

run_spot warmup "--target=50,50" "$@" > /dev/null
failed=0
for entry in "${SPOTS[@]}"; do
    line=$(run_spot "${entry%%|*}" "${entry#*|}" "$@")
    if [[ -z "$line" ]]; then
        echo "${entry%%|*}: no perf line (script error?)" >&2
        failed=1
    else
        echo "${line#\[Perf\] }"
    fi
done
exit "$failed"
