#!/usr/bin/env bash
# Usage: routes.sh --baseline | --compare --time=<hour>
# PERF_MAP_SIZES="2000 5000" selects a prefix of the ladder for a shorter session.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/benchmark.sh"

run_ride() {
    local variant="$1" size="$2" pair="$3"
    local time="${4:---time=10}"
    printf '%s %s voxels, pair %s\n' "$variant" "$size" "$pair" >&2
    run_sample "$variant" "$size" stream "$pair" 1 --route=stream --fps-report=30 "$time"
}

run_level() {
    local size="$1" pair
    if [[ "$mode" == --baseline ]]; then
        run_ride baseline "$size" 1
        return
    fi
    for ((pair=1; pair<=5; pair++)); do
        if ((pair % 2)); then
            run_ride baseline "$size" "$pair" && run_ride candidate "$size" "$pair" "$hour" || return 1
        else
            run_ride candidate "$size" "$pair" "$hour" && run_ride baseline "$size" "$pair" || return 1
        fi
    done
}

plan_ladder() {
    local variant size pair
    for variant in "${variants[@]}"; do
        prepare_variant "$variant" || return 1
        expect_run "$variant" "${sizes[0]}" stream 0
        for size in "${sizes[@]}"; do
            for ((pair=1; pair<=pairs; pair++)); do expect_run "$variant" "$size" stream "$pair"; done
        done
    done
}

run_ladder() {
    local index size previous=0 next
    run_ride baseline "${sizes[0]}" 0 || return 1
    if [[ "$mode" == --compare ]]; then
        run_ride candidate "${sizes[0]}" 0 "$hour" || return 1
    fi
    for index in "${!sizes[@]}"; do
        size=${sizes[index]}
        next=${sizes[index+1]:-0}
        run_level "$size" || return 1
        python3 "$PERF_TOOL" ladder "$session_dir" "$previous" "$size" "$next" || return 1
        previous=$size
    done
}

mode="${1:-}"
hour="${2:-}"
pairs=1
variants=(baseline)
report_args=()
case "$mode" in
    --baseline) [[ $# == 1 ]] || exit 2 ;;
    --compare)
        if [[ $# != 2 || ! "$hour" =~ ^--time=([01]?[0-9]|2[0-3])(\.[0-9]+)?$ ]]; then
            echo "Usage: $0 --compare --time=<hour from 0 to less than 24>" >&2
            exit 2
        fi
        pairs=5
        variants+=(candidate)
        report_args=(--experiment time)
        ;;
    *) echo "Usage: $0 --baseline | --compare --time=<hour>" >&2; exit 2 ;;
esac
ladder_sizes="${PERF_MAP_SIZES:-2000 5000 10000 20000}"
case "$ladder_sizes" in
    '2000'|'2000 5000'|'2000 5000 10000'|'2000 5000 10000 20000') ;;
    *) echo 'PERF_MAP_SIZES must be a prefix of "2000 5000 10000 20000"' >&2; exit 2 ;;
esac
read -r -a sizes <<< "$ladder_sizes"
start_session && plan_ladder || exit 1
failed=0
if ! run_ladder; then
    failed=1
    python3 "$PERF_TOOL" skip-remaining "$session_dir" "ladder stopped after a failed run or guard" || exit 1
fi
python3 "$PERF_TOOL" report "$session_dir" "${report_args[@]}" || failed=1
exit "$failed"
