#!/bin/bash -e

export NAME=skywalking

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Make a request to service-1"
# The Envoys are healthy before this is run, so these should pass first time:
# /trace/1 goes via envoy-1 and /trace/2 onward via envoy-2.
# They are kept until the wait_for records from CI have shown that.
wait_for 10 bash -c "responds_with 'Hello from behind Envoy (service 1)!' http://localhost:${PORT_PROXY}/trace/1"

run_log "Make a request to service-2"
wait_for 10 bash -c "responds_with 'Hello from behind Envoy (service 2)!' http://localhost:${PORT_PROXY}/trace/2"

# The traces of the requests are sent to the OAP, which stores them to BanyanDB.
# The services that sent them are listed when that has happened.
services_listed () {
    local service services
    services=$(_curl "http://localhost:${PORT_UI}/graphql" \
        -X POST \
        -H "Content-Type:application/json" \
        -d '{"query": "query { listServices { name } }"}') || return 1
    for service in envoy-proxy-front envoy-proxy-1 envoy-proxy-2; do
        grep -Fq "\"${service}\"" <<< "$services" || return 1
    done
}

run_log "View the traces in Skywalking UI"
responds_with \
    "<!DOCTYPE html>" \
    "http://localhost:${PORT_UI}"
wait_for 120 services_listed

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
