#!/bin/bash -e

export NAME=zipkin

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Make a request to service-1"
# The proxy is healthy before this is run, so this should pass first time.
# It is kept until the wait_for records from CI have shown that.
wait_for 10 bash -c "responds_with 'Hello from behind Envoy (service 1)!' http://localhost:${PORT_PROXY}/trace/1"

run_log "Make a request to service-2"
# service-2 is reached via envoy-2, which is also healthy before this is run.
wait_for 10 bash -c "responds_with 'Hello from behind Envoy (service 2)!' http://localhost:${PORT_PROXY}/trace/2"

run_log "View the traces in Zipkin UI"
responds_with \
    "<!DOCTYPE html>" \
    "http://localhost:${PORT_UI}/zipkin/"
