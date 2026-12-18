#!/usr/bin/env bash
# Runs the overworld at six fixed camera spots. --perf-detail saves JSONL and a Markdown report.
# Usage: tools/perf/benchmark.sh [seconds] [extra Godot user args...]
#
# Paired mode compares the default (baseline) with one `--<flag>=<value>` (candidate) and always
# saves the detail report; pair 0 is a warm-up (first spot only) and left out of the comparison:
#   tools/perf/benchmark.sh --pair [--spots=cabin,far] [--pairs=5] <seconds> -- --<flag>=<value> [Godot args...]
# Pair 0 and odd pairs run the baseline first, even pairs the candidate first. The flag's name
# is handed to `compare_runs.py report --experiment`, so nothing else may differ between the runs.
set -uo pipefail

PERF_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
PERF_TOOL="$PERF_ROOT/tools/perf/compare_runs.py"
PERF_SCENE=res://demo/scenes/overworld/overworld.tscn
GODOT="${GODOT:-/home/clemens/Documents/Programming/Godot/DungonFactoryProjekt/Godot_v4.8-stable_linux.x86_64}"
SPOTS=(cabin river edge far crowd storm)

# Flags the scripts set themselves; one of these as the experiment would break the pairing.
RESERVED_FLAGS=(map-size spot route fps-report perf-detail session-id revision variant frame-trace
    target distance pitch yaw)
base_options=()
shared_options=()

start_session() {
    local results="${PERF_RESULTS_DIR:-${TMPDIR:-/tmp}}"
    mkdir -p "$results" || return 1
    results=$(cd "$results" && pwd) || return 1
    session_dir=$(mktemp -d "$results/voxel-perf.XXXXXXXXXXXX") || return 1
    cache_dir=$(mktemp -d) || return 1
    trap 'rm -rf -- "$cache_dir"' EXIT
    session_id=${session_dir##*/}
    revision=$(git -C "$PERF_ROOT" describe --always --dirty) || return 1
    printf 'Run directory: %s\n' "$session_dir" >&2
}

prepare_variant() {
    mkdir -p "$session_dir/$1" "$cache_dir/$1/data" "$cache_dir/$1/cache" || return 1
    touch "$session_dir/$1/runs.jsonl" "$session_dir/$1/expected.tsv"
}

expect_run() {
    printf '%s\t%s\t%s\n' "$2" "$3" "$4" >> "$session_dir/$1/expected.tsv"
}

run_godot() {
    local variant="$1" prefix="$2"
    shift 2
    XDG_DATA_HOME="$cache_dir/$variant/data" XDG_CACHE_HOME="$cache_dir/$variant/cache" \
        systemd-run --user --scope -q -p MemoryMax=6G -p MemorySwapMax=0 \
        timeout -k 5s 240s python3 "$PERF_TOOL" measure "$prefix.rss" \
        "$GODOT" --path "$PERF_ROOT" --resolution 1920x1080 "$PERF_SCENE" -- "$@" \
        > "$prefix.log" 2>&1
}

run_sample() {
    local variant="$1" size="$2" spot="$3" pair="$4" detail="$5"
    shift 5
    local directory="$session_dir/$variant" exit_code=0 result=0
    local prefix="$directory/$size-$spot-$pair"
    local -a options=("$@" "--map-size=$size" "--spot=$spot")
    local -a diagnostics=()
    if ((detail)); then
        diagnostics=(--perf-detail "--session-id=$session_id" "--revision=$revision"
            "--variant=$variant" "--frame-trace=$prefix.csv")
    fi
    run_godot "$variant" "$prefix" "${options[@]}" "${diagnostics[@]}" || exit_code=$?
    if ((detail)); then
        python3 "$PERF_TOOL" record "$prefix" "$pair" "$spot" "$size" "$exit_code" "$PERF_SCENE" \
            -- "${options[@]}" >> "$directory/runs.jsonl" || result=1
    elif ((exit_code)) || [[ $(rg -cF '[Perf] ' "$prefix.log") != 1 ]]; then
        result=1
    fi
    if ((result)); then
        printf '%s: run failed (exit %s), see %s.log\n' "$spot" "$exit_code" "$prefix" >&2
        return 1
    fi
    if ((pair > 0)); then
        if ((detail)); then
            rg -o '\[Perf(JSON)?\] .*' "$prefix.log"
        else
            sed -n 's/^.*\[Perf\] //p' "$prefix.log"
        fi
    fi
}

# Pair 0 and odd pairs start with the baseline, even pairs with the candidate.
pair_order() {
    if (($1 % 2 == 0 && $1 > 0)); then echo "candidate baseline"; else echo "baseline candidate"; fi
}

# Runs `command... <variant>` for both variants of a pair in that pair's order.
run_pair() {
    local pair="$1" variant
    shift
    for variant in $(pair_order "$pair"); do "$@" "$variant" || return 1; done
}

# Sets `experiment` and `experiment_name` from a single --<flag>=<value>.
parse_experiment() {
    local argument="$1" reserved
    experiment="" experiment_name=""
    [[ "$argument" =~ ^--([a-z][a-z0-9-]*)=([^[:space:]]+)$ ]] || return 1
    for reserved in "${RESERVED_FLAGS[@]}"; do
        [[ "${BASH_REMATCH[1]}" != "$reserved" ]] || return 1
    done
    experiment="$argument"
    experiment_name="${BASH_REMATCH[1]}"
}

# Sets `variant_args`: the shared base options, and for the candidate the experiment replacing
# a base option of the same name.
variant_options() {
    local variant="$1" option
    variant_args=()
    for option in "${base_options[@]}"; do
        if [[ "$variant" != candidate || "${option#--}" != "$experiment_name="* ]]; then
            variant_args+=("$option")
        fi
    done
    if [[ "$variant" == candidate ]]; then variant_args+=("$experiment"); fi
    return 0
}

spot_options() {
    local spot="$1" size="$2" x=50 z=50
    camera=()
    case "$spot" in
        river) x=22; z=45 ;;
        edge) x=78; z=78 ;;
        far) camera+=(--distance=50 --pitch=-50) ;;
        crowd) camera+=(--agents=500,1000) ;;
        storm) camera+=(--weather=storm) ;;
    esac
    local target
    target=$(LC_ALL=C awk -v x="$x" -v z="$z" -v size="$size" 'BEGIN {printf "%.6g,%.6g", x*size/2000, z*size/2000}')
    camera=("--target=$target" "${camera[@]}")
}

benchmark_main() {
    local seconds="${1:-8}" argument size=2000 detail=0 failed=0
    shift || true
    local -a options=() camera=()
    for argument in "$@"; do
        case "$argument" in
            --perf-detail|--perf-detail=*) detail=1 ;;
            --map-size=*) size=${argument#*=} ;;
            *) options+=("$argument") ;;
        esac
    done
    if [[ ! "$size" =~ ^[1-9][0-9]*$ ]]; then
        echo "Expected a positive --map-size in voxels" >&2
        return 2
    fi
    start_session && prepare_variant baseline || return 1
    local spot
    expect_run baseline "$size" cabin 0
    for spot in "${SPOTS[@]}"; do expect_run baseline "$size" "$spot" 1; done
    spot_options cabin "$size"
    if run_sample baseline "$size" cabin 0 "$detail" "--fps-report=$seconds" "${camera[@]}" "${options[@]}"; then
        for spot in "${SPOTS[@]}"; do
            spot_options "$spot" "$size"
            run_sample baseline "$size" "$spot" 1 "$detail" "--fps-report=$seconds" \
                "${camera[@]}" "${options[@]}" || failed=1
        done
    else
        failed=1
        if ((detail)); then
            python3 "$PERF_TOOL" skip-remaining "$session_dir" "warm-up failed" || return 1
        fi
    fi
    if ((detail)); then
        python3 "$PERF_TOOL" report "$session_dir" || failed=1
    elif ((failed == 0)); then
        rm -r -- "$session_dir"
    fi
    return "$failed"
}

run_spot_variant() {
    local size="$1" spot="$2" pair="$3" seconds="$4" variant="$5"
    variant_options "$variant"
    spot_options "$spot" "$size"
    run_sample "$variant" "$size" "$spot" "$pair" 1 "--fps-report=$seconds" \
        "${camera[@]}" "${shared_options[@]}" "${variant_args[@]}"
}

# --pair [--spots=<list>] [--pairs=<n>] <seconds> -- --<flag>=<value> [Godot args...]
benchmark_pair_main() {
    local -a spots=("${SPOTS[@]}") camera=() variant_args=()
    local pairs=5 size=2000 failed=0 seconds spot pair variant argument
    while [[ "${1:-}" == --spots=* || "${1:-}" == --pairs=* ]]; do
        case "$1" in
            --spots=*) IFS=, read -r -a spots <<< "${1#*=}" ;;
            --pairs=*) pairs="${1#*=}" ;;
        esac
        shift
    done
    seconds="${1:-}"
    if [[ ! "$seconds" =~ ^[1-9][0-9]*$ || "${2:-}" != -- || ! "$pairs" =~ ^[1-9][0-9]*$ ]] \
        || ! parse_experiment "${3:-}"; then
        echo "Usage: $0 --pair [--spots=a,b] [--pairs=n] <seconds> -- --<flag>=<value> [Godot args...]" >&2
        return 2
    fi
    shift 3
    for argument in "$@"; do
        case "$argument" in
            --map-size=*) size=${argument#*=} ;;
            *) shared_options+=("$argument") ;;
        esac
    done
    if [[ ! "$size" =~ ^[1-9][0-9]*$ ]]; then
        echo "Expected a positive --map-size in voxels" >&2
        return 2
    fi
    for spot in "${spots[@]}"; do
        [[ " ${SPOTS[*]} " == *" $spot "* ]] || { echo "Unknown spot: $spot" >&2; return 2; }
    done
    start_session || return 1
    for variant in baseline candidate; do
        prepare_variant "$variant" || return 1
        expect_run "$variant" "$size" "${spots[0]}" 0
        for spot in "${spots[@]}"; do
            for ((pair=1; pair<=pairs; pair++)); do expect_run "$variant" "$size" "$spot" "$pair"; done
        done
    done
    if run_pair 0 run_spot_variant "$size" "${spots[0]}" 0 "$seconds"; then
        for ((pair=1; pair<=pairs; pair++)); do
            for spot in "${spots[@]}"; do
                run_pair "$pair" run_spot_variant "$size" "$spot" "$pair" "$seconds" || failed=1
            done
        done
    else
        failed=1
        python3 "$PERF_TOOL" skip-remaining "$session_dir" "warm-up failed" || return 1
    fi
    python3 "$PERF_TOOL" report "$session_dir" --experiment "$experiment_name" || failed=1
    return "$failed"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    if [[ "${1:-}" == --pair ]]; then
        shift
        benchmark_pair_main "$@"
    else
        benchmark_main "$@"
    fi
fi
