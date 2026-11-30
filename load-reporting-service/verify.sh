#!/bin/bash -e

export NAME=load-reporting-service
export UPARGS="--scale http_service=2"

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Send requests"
# The proxy is healthy before this is run, so this should pass first time. If it
# were not, the early requests would race its startup, and no 200s would be logged.
# It is kept until the wait_for records from CI have shown that.
wait_for 10 bash -c "curl -sf http://localhost:${PORT_PROXY0}/service/load -o /dev/null"
bash send_requests.sh 2> /dev/null
run_log "Check logs: http 1"
"${DOCKER_COMPOSE[@]}" logs http_service | grep http_service-1 | grep HTTP | grep 200

run_log "Check logs: http 2"
"${DOCKER_COMPOSE[@]}" logs http_service | grep http_service-2 | grep HTTP | grep 200

wait_for 20 bash -c "${DOCKER_COMPOSE[*]} logs lrs_server | grep 'up and running'"

run_log "Check logs: lrs_server"
"${DOCKER_COMPOSE[@]}" logs lrs_server | grep "up and running"

run_log "Check logs: envoy is connect to lrs_server"
responds_with \
    upstream_rq_200 \
    "http://localhost:${PORT_ADMIN}/stats?filter=load_reporting_cluster"

wait_for 10 bash -c "${DOCKER_COMPOSE[*]} logs lrs_server | grep 'Got stats from cluster'"

run_log "Check logs: lrs_server works normally"
"${DOCKER_COMPOSE[@]}" logs lrs_server | grep "Got stats from cluster"

# TODO(phlax): add some test/docs for interacting with load reporting server
