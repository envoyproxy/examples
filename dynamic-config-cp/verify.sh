#!/bin/bash -e

export NAME=dynamic-config-cp
export UPARGS=" proxy"
# Envoy is not ready until the control plane has configured it, so do not wait
# for it to be healthy.
export UPNOWAIT=1

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Check port ${PORT_PROXY} is not open (still shows as succeeded)"
nc -zv localhost "${PORT_PROXY}" |& grep -v open

run_log "Check the static cluster"
# the admin interface has no healthcheck; retry until it is serving.
wait_for 10 bash -c "curl -s http://localhost:${PORT_ADMIN}/config_dump | jq -r '.configs[1].static_clusters' | grep 'go-control-plane'"

run_log "Check there is no config for dynamic clusters"
curl -s "http://localhost:${PORT_ADMIN}/config_dump" \
    | jq -r '.configs[1].dynamic_active_clusters // "NO_CLUSTERS"' \
    | grep NO_CLUSTERS

run_log "Bring up go-control-plane"
# Envoy has been failing to connect to the control plane, and backs off for
# up to 2s (see `retry_back_off` in envoy.yaml) before it tries again. It is
# healthy once it has its configuration, so wait for that too.
compose_up --build --wait -d go-control-plane proxy
wait_for 45 sh -c "\
         curl -s \"http://localhost:${PORT_PROXY}\" \
         | jq -r '.hostname' \
         | grep service1"

run_log "Check for response from service1 backend"
curl -s "http://localhost:${PORT_PROXY}" \
    | jq -r '.hostname' \
    | grep service1

run_log "Check config for active clusters"
curl -s "http://localhost:${PORT_ADMIN}/config_dump" \
    | jq -r '.configs[1].dynamic_active_clusters' \
    | grep '"version_info": "1"'
curl -s "http://localhost:${PORT_ADMIN}/config_dump" \
    | jq -r '.configs[1].dynamic_active_clusters' \
    | grep '"address": "service1"'

run_log "Bring down the control plane"
"${DOCKER_COMPOSE[@]}" stop go-control-plane

wait_for 10 sh -c "\
         curl -s \"http://localhost:${PORT_ADMIN}/config_dump\" \
         | jq -r '.configs[1].dynamic_active_clusters' \
         | grep '\"version_info\": \"1\"'"

run_log "Check for continued response from service1 backend"
curl -s "http://localhost:${PORT_PROXY}" \
    | jq -r '.hostname' \
    | grep service1

run_log "Check config for active clusters"
curl -s "http://localhost:${PORT_ADMIN}/config_dump" \
    | jq -r '.configs[1].dynamic_active_clusters' \
    | grep '"version_info": "1"'
curl -s "http://localhost:${PORT_ADMIN}/config_dump" \
    | jq -r '.configs[1].dynamic_active_clusters' \
    | grep '"address": "service1"'

run_log "Edit resource.go"
sed -i'.bak' s/service1/service2/ resource.go
sed -i'.bak2' s/\"1\",/\"2\",/ resource.go

run_log "Bring back up the control plane"
retry 3 "${DOCKER_COMPOSE[@]}" build go-control-plane
"${DOCKER_COMPOSE[@]}" up --build --wait -d go-control-plane


run_log "Check for response from service2 backend"
# As above, Envoy may not reconnect for up to 2s.
wait_for 45 sh -c "\
         curl -s \"http://localhost:${PORT_PROXY}\" \
         | jq -r '.hostname' \
         | grep service2"

run_log "Check config for active clusters pointing to service2"
wait_for 10 bash -c "curl -s http://localhost:${PORT_ADMIN}/config_dump | jq -r '.configs[1].dynamic_active_clusters' | grep '\"version_info\": \"2\"'"
wait_for 10 bash -c "curl -s http://localhost:${PORT_ADMIN}/config_dump | jq -r '.configs[1].dynamic_active_clusters' | grep '\"address\": \"service2\"'"

mv resource.go.bak resource.go
