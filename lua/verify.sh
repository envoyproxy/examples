#!/bin/bash -e

export NAME=lua

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"


run_log "Test common Lua script"
# The proxy is healthy before this is run, so this should pass first time.
# It is kept until the wait_for records from CI have shown that.
wait_for 10 bash -c "responds_with '\"foo\": \"bar\"' http://localhost:${PORT_PROXY}"

run_log "Test route-specific Lua script"
responds_with_header \
    "header_key_1: header_value_1" \
    "http://localhost:${PORT_PROXY}/multiple/lua/scripts"

# TODO(phlax): Add some docs/tests for web service
