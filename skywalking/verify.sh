#!/bin/bash -e

export NAME=skywalking

# NB: This allows ES to run in a low-resource environment,
#   dont do this in a production environment.
export ES_MAX_HEADROOM=1GB
export ES_WATERMARK_FLOOD_FROZEN=99%
export ES_WATERMARK_FLOOD=99%
export ES_WATERMARK_HIGH=99%
export ES_WATERMARK_LOW=99%


# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Make a request to service-1"
# The Envoys are healthy before this is run, so these should pass first time:
# /trace/1 goes via envoy-1 and /trace/2 onward via envoy-2.
# They are kept until the wait_for records from CI have shown that.
wait_for 10 bash -c "responds_with 'Hello from behind Envoy (service 1)!' http://localhost:${PORT_PROXY}/trace/1"

run_log "Make a request to service-2"
wait_for 10 bash -c "responds_with 'Hello from behind Envoy (service 2)!' http://localhost:${PORT_PROXY}/trace/2"

run_log "View the traces in Skywalking UI"
responds_with \
    "<!DOCTYPE html>" \
    "http://localhost:${PORT_UI}"

run_log "Test OAP Server"
responds_with \
    "getEndpoints" \
    "http://localhost:${PORT_UI}/graphql" \
    -X POST \
    -H "Content-Type:application/json" \
    -d "{ \"query\": \"query queryEndpoints(\$serviceId: ID!, \$keyword: String!) {
            getEndpoints: searchEndpoint(serviceId: \$serviceId, keyword: \$keyword, limit: 100) {
                key: id
                label: name
            }
          }\",
          \"variables\": { \"serviceId\": \"\", \"keyword\": \"\" }
        }"

responds_with \
    "currentTimestamp" \
    "http://localhost:${PORT_UI}/graphql" \
    -X POST \
    -H "Content-Type:application/json" \
    -d "{ \"query\": \"query queryOAPTimeInfo {
            getTimeInfo {
                timezone
                currentTimestamp
            }
          }\",
          \"variables\": {}
        }"
