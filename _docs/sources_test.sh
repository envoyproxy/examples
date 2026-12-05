#!/usr/bin/env bash

# Checks that the Sphinx sources (`//_docs:sources`) are the docs tarball (`//:docs`): the same
# files, with the same contents.

set -euo pipefail

: "${DOCS:?DOCS must be set}"
: "${DOCS_SOURCES:?DOCS_SOURCES must be set}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/docs" "$tmp/sources"
tar -xf "$DOCS" -C "$tmp/docs"
tar -xf "$DOCS_SOURCES" -C "$tmp/sources"

[[ -n "$(find "$tmp/docs" -type f -name '*.rst')" ]] || {
    echo "FAIL: no docs in ${DOCS}" >&2
    exit 1
}
diff -r "$tmp/docs" "$tmp/sources"
echo "PASS"
