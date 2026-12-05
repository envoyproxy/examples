#!/bin/bash -e

# Check that there is a build cache, in the cache of GitHub Actions, for each of
# the examples that are named: BuildKit keeps an index of one for each image,
# with a key that begins with its scope, which is the version of Envoy that the
# examples are run with, if that is not their default, and the name of the
# example (see `EXAMPLES_BUILD_CACHE_*`, in `verify-common.sh`).
#
# The examples that have none are printed, and it fails if there are any.
#
#   GH_TOKEN=... ENVOY_VERSION=... _tools/build_cache_written.sh <repository> <ref> <example>...

repository="$1"
ref="$2"
shift 2
scope="${ENVOY_VERSION:+${ENVOY_VERSION}-}"

missing=()
for example in "$@"; do
    written=$(gh api "repos/${repository}/actions/caches?key=index-${scope}${example}-&ref=${ref}" -q .total_count) || written=0
    if [[ "$written" == 0 ]]; then
        missing+=("$example")
    fi
done

if ((${#missing[@]})); then
    echo "${missing[*]}"
    exit 1
fi
