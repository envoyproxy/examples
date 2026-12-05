#!/usr/bin/env bash

# Writes the docs of the examples to a directory: the `example.rst` of each as `<example>.rst`,
# and a `toctree.rst` of them.
#
# Usage: docs_rst.sh <example.rst>... <directory>

set -euo pipefail

ARGS=()
for arg in "$@"; do
    # The paths can be given as one argument.
    read -ra paths <<< "$arg"
    ARGS+=("${paths[@]}")
done
OUT_DIR="${ARGS[$((${#ARGS[@]} - 1))]}"
unset "ARGS[$((${#ARGS[@]} - 1))]"

mkdir -p "$OUT_DIR"
EXAMPLES=()
for location in "${ARGS[@]}"; do
    if [[ "$location" == *filter-cc* ]]; then
        example="filter-cc"
    elif [[ "$location" == *wasm-cc* ]]; then
        example="wasm-cc"
    else
        example="$(basename "$(dirname "$location")")"
    fi
    cp -L "$location" "${OUT_DIR}/${example}.rst"
    EXAMPLES+=("$example")
done

{
    echo ".. toctree::"
    echo "    :maxdepth: 1"
    echo ""
    printf '    %s\n' "${EXAMPLES[@]}" | sort
} > "${OUT_DIR}/toctree.rst"
