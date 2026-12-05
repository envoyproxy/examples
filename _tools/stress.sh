#!/bin/bash -e

# Run the example tests repeatedly, optionally under contention, and report
# which examples failed and which `wait_for` calls were needed.
#
# Flakes in the examples are mostly startup races that only show when a
# machine is busy, so the contention is made deliberately rather than waited
# for:
#
#   STRESS_RUNS           how many times to run the targets (default 3)
#   STRESS_TARGETS        what to run (default //:verify_examples)
#   STRESS_JOBS           examples to run at once, regardless of the CPUs
#                         available (default: left to Bazel)
#   STRESS_LOAD           number of CPU hogs to run alongside (default 0)
#   STRESS_THROTTLE_CPUS  CPU limit applied to each example container as it is
#                         created, eg 0.25 (default: no limit). Only containers
#                         of compose projects run from this workspace's Bazel
#                         output tree, ie by these tests, are limited.
#   STRESS_THROTTLE_SERVICES
#                         regex of compose services to limit (default: all).
#                         Limiting one side of an example at a time shows
#                         which side it is that others fail to wait for.
#   STRESS_OUT            where to write results (default ./stress)
#
# Each run is a whole invocation rather than `--runs_per_test`, as runs of
# the same example share a compose project and cannot overlap.
#
# Exits non-zero if any run of any example failed.

STRESS_RUNS="${STRESS_RUNS:-3}"
STRESS_TARGETS="${STRESS_TARGETS:-//:verify_examples}"
STRESS_JOBS="${STRESS_JOBS:-}"
STRESS_LOAD="${STRESS_LOAD:-0}"
STRESS_THROTTLE_CPUS="${STRESS_THROTTLE_CPUS:-}"
STRESS_THROTTLE_SERVICES="${STRESS_THROTTLE_SERVICES:-.*}"
STRESS_OUT="${STRESS_OUT:-stress}"
# The summary reports the settings
export STRESS_RUNS STRESS_JOBS STRESS_LOAD STRESS_THROTTLE_CPUS STRESS_THROTTLE_SERVICES

TOOLS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKGROUND=()
FAILED=""

cleanup () {
    local pid
    for pid in "${BACKGROUND[@]}"; do
        pkill -P "$pid" 2> /dev/null || true
        kill "$pid" 2> /dev/null || true
    done
}
trap cleanup EXIT

# Limit example containers as they are created. Done from outside so that it
# applies to every example without touching its compose file.
# arg 1: the directory that the tests run their compose projects beneath
throttle () {
    local root="$1" id service dir
    docker events \
           --filter type=container \
           --filter event=create \
           --format '{{.Actor.ID}} {{index .Actor.Attributes "com.docker.compose.service"}} {{index .Actor.Attributes "com.docker.compose.project.working_dir"}}' \
        | while read -r id service dir; do
        # The daemon may be shared: leave anything else that is created alone
        [[ "$dir" == "${root}/"* ]] || continue
        [[ -n "$service" && "$service" =~ ^(${STRESS_THROTTLE_SERVICES})$ ]] || continue
        if docker update --cpus "$STRESS_THROTTLE_CPUS" "$id" > /dev/null; then
            echo "$service" >> "${STRESS_OUT}/throttled.log"
        fi
    done
}

run_tests () {
    local run="$1" args=() code=0 envoy_flags targets
    read -ra args <<< "${BAZEL_BUILD_EXTRA_OPTIONS:-}"
    envoy_flags="$("$(dirname "${BASH_SOURCE[0]}")/envoy_flags.sh")" || return 1
    read -ra envoy_flags <<< "$(echo "$envoy_flags" | tr '\n' ' ')"
    args+=("${envoy_flags[@]}")
    read -ra targets <<< "$STRESS_TARGETS"
    touch "${STRESS_OUT}/.run-started"
    # Every run must run the tests, however they went last time
    args+=(--config=examples --keep_going --color=no --test_output=errors --nocache_test_results)
    if [[ -n "$STRESS_JOBS" ]]; then
        # Local tests are limited by all three of these
        args+=("--jobs=${STRESS_JOBS}" "--local_test_jobs=${STRESS_JOBS}" "--local_resources=cpu=${STRESS_JOBS}")
    fi
    bazel test "${args[@]}" "${targets[@]}" 2>&1 | tee "${STRESS_OUT}/run-${run}.log"
    code="${PIPESTATUS[0]}"
    # 3: the build was ok but some tests failed, which is what is being looked for
    if [[ "$code" == 3 ]]; then
        FAILED=1
    elif [[ "$code" != 0 ]]; then
        echo "ERROR: bazel test exited ${code} (run ${run})" >&2
        return "$code"
    fi
}

collect () {
    local run="$1" log
    sed -nE "s|^//:([^ ]+)_result +(\(cached\) )?([A-Z_ ]+[A-Z])( in .*)?\$|${run}\t\1\t\3|p" \
        "${STRESS_OUT}/run-${run}.log" >> "${STRESS_OUT}/results.tsv"
    # Test outputs are read-only and are left in place by Bazel for any test
    # that did not run this time, so take only the records this run wrote.
    for log in bazel-testlogs/*_result/test.outputs/*.wait_for.tsv; do
        [[ -e "$log" && "$log" -nt "${STRESS_OUT}/.run-started" ]] || continue
        sed "s|^|${run}\t|" "$log" >> "${STRESS_OUT}/wait_for.tsv"
    done
}

mkdir -p "$STRESS_OUT"
STRESS_OUT="$(cd "$STRESS_OUT" && pwd)"
rm -f "${STRESS_OUT}"/run-*.log
: > "${STRESS_OUT}/results.tsv"
: > "${STRESS_OUT}/wait_for.tsv"
: > "${STRESS_OUT}/throttled.log"

if [[ -n "$STRESS_THROTTLE_CPUS" ]]; then
    # Ask before the watcher is put in the background, or it would wait for
    # Bazel behind the first run of the tests and miss it.
    OUTPUT_BASE="$(bazel info output_base)"
    throttle "$OUTPUT_BASE" &
    BACKGROUND+=("$!")
fi
for ((i=0; i<STRESS_LOAD; i++)); do
    sha256sum /dev/zero &
    BACKGROUND+=("$!")
done

for ((run=1; run<=STRESS_RUNS; run++)); do
    echo "> stress run ${run}/${STRESS_RUNS}"
    run_tests "$run"
    collect "$run"
done

"${TOOLS}/stress_summary.sh" "$STRESS_OUT" | tee "${STRESS_OUT}/summary.md"

if [[ ! -s "${STRESS_OUT}/results.tsv" ]]; then
    echo "ERROR: no test results were found" >&2
    exit 1
fi
if [[ -n "$STRESS_THROTTLE_CPUS" && ! -s "${STRESS_OUT}/throttled.log" ]]; then
    echo "ERROR: a CPU limit was asked for but no container was given one" >&2
    exit 1
fi
# Not every failed test need be one that the results recognise
if [[ -n "$FAILED" ]] || awk -F'\t' '$3 != "PASSED" {found = 1} END {exit !found}' "${STRESS_OUT}/results.tsv"; then
    exit 1
fi
