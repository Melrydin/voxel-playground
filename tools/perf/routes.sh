#!/usr/bin/env bash
# Camera rides over growing maps (--route=bounded: the focus never moves faster than 10 m/s).
# Usage: routes.sh --baseline | --compare --<flag>=<value>
# --compare pairs the default (baseline) with one experiment flag (candidate), e.g.
# `--time=12` or `--chunk-padding=script`; the flag's name goes to `compare_runs.py report
# --experiment`, so nothing else may differ. Pair 0 is a warm-up and left out of the comparison.
# PERF_MAP_SIZES="2000 5000" selects a prefix of the ladder for a shorter session.
# PERF_PAIRS=<n> sets the pairs per rung (default 5).
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/benchmark.sh"

ROUTE=bounded

run_ride() {
    local size="$1" pair="$2" variant="$3"
    variant_options "$variant"
    printf '%s %s voxels, pair %s\n' "$variant" "$size" "$pair" >&2
    run_sample "$variant" "$size" "$ROUTE" "$pair" 1 --route="$ROUTE" --fps-report=30 "${variant_args[@]}"
}

run_level() {
    local size="$1" pair
    if [[ "$mode" == --baseline ]]; then
        run_ride "$size" 1 baseline
        return
    fi
    for ((pair=1; pair<=pairs; pair++)); do run_pair "$pair" run_ride "$size" "$pair" || return 1; done
}

plan_ladder() {
    local variant size pair
    for variant in "${variants[@]}"; do
        prepare_variant "$variant" || return 1
        expect_run "$variant" "${sizes[0]}" "$ROUTE" 0
        for size in "${sizes[@]}"; do
            for ((pair=1; pair<=pairs; pair++)); do expect_run "$variant" "$size" "$ROUTE" "$pair"; done
        done
    done
}

run_ladder() {
    local index size previous=0 next
    if [[ "$mode" == --compare ]]; then
        run_pair 0 run_ride "${sizes[0]}" 0 || return 1
    else
        run_ride "${sizes[0]}" 0 baseline || return 1
    fi
    for index in "${!sizes[@]}"; do
        size=${sizes[index]}
        next=${sizes[index+1]:-0}
        run_level "$size" || return 1
        python3 "$PERF_TOOL" ladder "$session_dir" "$previous" "$size" "$next" || return 1
        previous=$size
    done
}

parse_mode() {
    case "$mode" in
        --baseline) [[ $# == 1 ]] || return 1 ;;
        --compare)
            [[ $# == 2 ]] && parse_experiment "$2" || return 1
            if [[ "$experiment_name" == time && ! "$2" =~ ^--time=([01]?[0-9]|2[0-3])(\.[0-9]+)?$ ]]; then
                return 1
            fi
            pairs="${PERF_PAIRS:-5}"
            [[ "$pairs" =~ ^[1-9][0-9]*$ ]] || return 1
            variants+=(candidate)
            report_args=(--experiment "$experiment_name")
            ;;
        *) return 1 ;;
    esac
}

routes_main() {
    mode="${1:-}"
    pairs=1
    variants=(baseline)
    report_args=()
    experiment="" experiment_name=""
    base_options=(--time=10)
    if ! parse_mode "$@"; then
        echo "Usage: $0 --baseline | --compare --<flag>=<value> (time: hour from 0 to less than 24)" >&2
        return 2
    fi
    local ladder_sizes="${PERF_MAP_SIZES:-2000 5000 10000 20000}" failed=0
    case "$ladder_sizes" in
        '2000'|'2000 5000'|'2000 5000 10000'|'2000 5000 10000 20000') ;;
        *) echo 'PERF_MAP_SIZES must be a prefix of "2000 5000 10000 20000"' >&2; return 2 ;;
    esac
    read -r -a sizes <<< "$ladder_sizes"
    start_session && plan_ladder || return 1
    if ! run_ladder; then
        failed=1
        python3 "$PERF_TOOL" skip-remaining "$session_dir" "ladder stopped after a failed run or guard" || return 1
    fi
    python3 "$PERF_TOOL" report "$session_dir" "${report_args[@]}" || failed=1
    return "$failed"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    routes_main "$@"
fi
