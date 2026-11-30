#!/bin/bash -e

export NAME=reverse_tunnel

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

# The reverse tunnel stats are hidden by default.
has_stat () {
    local port="$1" stat="$2"
    _curl "http://localhost:${port}/stats?hidden=include" | grep -E "^${stat}: [1-9]"
}

run_log "Check the initiator has connected its tunnels"
# The tunnels are opened once Envoy has started, and there is one for each worker.
wait_for 30 has_stat "${PORT_ADMIN1}" "downstream_reverse_connection.cluster.upstream-cluster.connected"

run_log "Check the responder has accepted the tunnels"
wait_for 10 has_stat "${PORT_ADMIN0}" "upstream_reverse_connection.clusters.downstream-cluster"
wait_for 10 has_stat "${PORT_ADMIN0}" "upstream_reverse_connection.nodes.downstream-node"

run_log "Request the service through a tunnel, by the initiator's cluster"
_curl -H "x-cluster-id: downstream-cluster" "http://localhost:${PORT_PROXY}/downstream_service" \
    | jq -e '.hostname == "service" and .path == "/downstream_service"'

run_log "Request the service through a tunnel, by the initiator's node"
_curl -H "x-node-id: downstream-node" "http://localhost:${PORT_PROXY}/downstream_service" \
    | jq -e '.hostname == "service" and .path == "/downstream_service"'
