#!/bin/bash -e

export NAME=rbac

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

run_log "Test upstream with access denied response"
# The proxy is healthy before this is run, so this should pass first time.
# It is kept until the wait_for records from CI have shown that.
wait_for 10 bash -c "responds_with 'RBAC: access denied' http://localhost:${PORT_PROXY}"

run_log "Test authorized upstream response"
responds_without "RBAC: access denied" "http://localhost:${PORT_PROXY}" -H "Referer: https://www.envoyproxy.io/docs/envoy"

run_log "Check admin stats"
responds_with rbac "http://localhost:${PORT_ADMIN}/stats?fitler=rbac"
