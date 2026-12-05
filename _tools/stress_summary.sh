#!/bin/bash -e

# Summarise the results of `_tools/stress.sh` as markdown.
#
#   results.tsv:  run, example, status
#   wait_for.tsv: run, name, caller, attempts, elapsed seconds, limit, result

DIR="${1:-stress}"

echo "## Stress: examples"
echo
echo "Settings: runs=${STRESS_RUNS:-?} jobs=${STRESS_JOBS:-default} load=${STRESS_LOAD:-0}" \
     "throttle=${STRESS_THROTTLE_CPUS:-none} (${STRESS_THROTTLE_SERVICES:-.*})"
if [[ -s "${DIR}/throttled.log" ]]; then
    echo
    echo "$(wc -l < "${DIR}/throttled.log") containers were given a CPU limit."
fi
echo

awk -F'\t' '
    {runs[$2]++; if ($3 != "PASSED") {bad[$2]++; how[$2] = how[$2] " " $1 ":" $3}}
    END {
        for (e in runs) {total++; if (e in bad) failed++}
        printf "%d of %d examples failed at least once.\n\n", failed, total
        if (!failed) exit
        print "| example | failed | runs | which |"
        print "| --- | --- | --- | --- |"
        fflush()
        for (e in bad) printf "| %s | %d | %d |%s |\n", e, bad[e], runs[e], how[e] | "sort"
        close("sort")
    }' "${DIR}/results.tsv"

echo
echo "## Stress: wait_for"
echo

awk -F'\t' '
    {
        k = $2 "\t" $3 "\t" $6
        n[k]++
        if ($4 > max[k]) max[k] = $4
        if ($5 > slow[k]) slow[k] = $5
        if ($4 > 1) needed[k]++
        if ($7 != "ok") failed[k]++
    }
    END {
        for (k in n) {total++; if (needed[k] || failed[k]) used++}
        printf "%d of %d waits were needed (took more than one attempt, or failed) at least once.\n", used, total
        printf "The other %d passed first time on every run.\n\n", total - used
        if (!used) exit
        print "| example | caller | limit | calls | needed | failed | max attempts | max seconds |"
        print "| --- | --- | --- | --- | --- | --- | --- | --- |"
        fflush()
        for (k in n) {
            if (!(needed[k] || failed[k])) continue
            split(k, p, "\t")
            printf "| %s | %s | %d | %d | %d | %d | %d | %d |\n", \
                p[1], p[2], p[3], n[k], needed[k], failed[k], max[k], slow[k] | "sort"
        }
        close("sort")
    }' "${DIR}/wait_for.tsv"
