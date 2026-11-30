#!/bin/bash -e

export NAME=jaeger-tracing

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

wait_for 10 bash -c "responds_with Hello http://localhost:${PORT_PROXY}/trace/1"

run_log "Test services"
responds_with \
    Hello \
    "http://localhost:${PORT_PROXY}/trace/1"

run_log "Test Jaeger UI"
responds_with \
    "<!doctype html>" \
    "http://localhost:${PORT_UI}"

front_proxy_tags () {
    _curl "http://localhost:${PORT_UI}/api/traces?service=front-proxy&limit=1" \
        | jq -e '[.data[0].spans[].tags[] | select(.key | startswith("tag_"))]
                 | from_entries
                 | (.tag_literal == "literal value"
                    and .tag_request_header == "/trace/1"
                    and (.tag_env_hostname | length > 0)
                    and .tag_metadata == "hello from lua")'
}

run_log "Test the custom tags of the front proxy's span"
# Envoy sends its spans to Jaeger every few seconds.
wait_for 20 front_proxy_tags
