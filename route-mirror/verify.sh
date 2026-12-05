#!/bin/bash -e

export NAME=route-mirroring

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Make a request to the statically mirrored route"
wait_for 10 bash -c "responds_with 'Hello from behind Envoy (service 1)!' http://localhost:${PORT_PROXY}/service/1"

run_log "View logs for the request mirrored by request header"
wait_for 10 bash -c "${DOCKER_COMPOSE[*]} logs service1 | grep --quiet 'Host: localhost:${PORT_PROXY}'"
wait_for 10 bash -c "${DOCKER_COMPOSE[*]} logs service1-mirror | grep --quiet 'Host: localhost-shadow:${PORT_PROXY}'"
wait_for 10 bash -c "${DOCKER_COMPOSE[*]} logs service1-mirror | grep --quiet 'GET'"

run_log "Make a request to the route mirrored by request header"
responds_with \
    "Hello from behind Envoy (service 2)!" \
    "http://localhost:${PORT_PROXY}/service/2" \
    --header 'x-mirror-cluster: service2-mirror'

run_log "View logs for the request mirrored by request header"
wait_for 10 bash -c "${DOCKER_COMPOSE[*]} logs service2 | grep --quiet 'Host: localhost:${PORT_PROXY}'"
wait_for 10 bash -c "${DOCKER_COMPOSE[*]} logs service2-mirror | grep --quiet 'Host: localhost-shadow:${PORT_PROXY}'"
wait_for 10 bash -c "${DOCKER_COMPOSE[*]} logs service2-mirror | grep --quiet 'GET'"

run_log "Missing or invalid cluster name in request header"
responds_with \
    "Hello from behind Envoy (service 2)!" \
    "http://localhost:${PORT_PROXY}/service/2"
responds_with \
    "Hello from behind Envoy (service 2)!" \
    "http://localhost:${PORT_PROXY}/service/2" \
    --header 'x-mirror-cluster: service2-mirror-non-existent'
"${DOCKER_COMPOSE[@]}" logs service2-mirror | grep -c GET | grep --quiet 1
