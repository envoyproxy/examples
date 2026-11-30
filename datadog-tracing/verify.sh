#!/bin/bash -e

export NAME=datadog-tracing

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Make a request to http service"
# The proxy is healthy before this is run, so this should pass first time.
# It is kept until the wait_for records from CI have shown that.
wait_for 10 bash -c "responds_with_header 'x-datadog-trace-id' http://localhost:${PORT_PROXY}"
