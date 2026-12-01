#!/bin/bash -e

if [[ -n "${TEST_SRCDIR:-}" ]]; then
    root="$TEST_SRCDIR/$TEST_WORKSPACE"
else
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi
work="$(mktemp -d)"
export NAME=fixture MANUAL=1 PORT_MANIFEST_DIR="$work"
# shellcheck source=verify-common.sh
. "$root/verify-common.sh"
trap 'rm -rf "$work"' EXIT

fail () {
    echo "ERROR: $*" >&2
    exit 1
}

read -r low high < /proc/sys/net/ipv4/ip_local_port_range
first="$low"
second=$((low + 1))
third=$((low + 2))

compose () {
    local first="$first" second="$second"
    if [[ -e "$work/up" ]]; then
        first=$((first + 10))
        second=$((second + 10))
    fi
    case "$1" in
        config)
            cat <<'JSON'
{"services":{"envoy":{"environment":{"SUPPORT_LEVEL":"high","URL":"${PORT_LINK:-10000}"},"ports":[{"published":"${PORT_PROXY0:-80}","target":80},{"published":"${PORT_PROXY1:-81}","target":80},{"published":"${PORT_PIN:-8081}","target":8081}]}}}
JSON
            ;;
        port)
            printf '0.0.0.0:%s\n[::]:%s\n0.0.0.0:%s\n' "$first" "$first" "$second"
            ;;
        up)
            # Runs in a subshell: a later `up` moves the ports along by 10
            # shellcheck disable=SC2153
            echo "$PORT_PROXY0 $PORT_PROXY1 $PORT_PIN $PORT_LINK" > "$work/up"
            ;;
        ps)
            printf '{"Service":"envoy","Publishers":[{"PublishedPort":%s,"TargetPort":80,"Protocol":"tcp"},{"PublishedPort":%s,"TargetPort":80,"Protocol":"tcp"},{"PublishedPort":10000,"TargetPort":8081,"Protocol":"tcp"},{"PublishedPort":0,"TargetPort":90,"Protocol":"tcp"}]}\n' "$first" "$second"
            ;;
    esac
}
DOCKER_COMPOSE=(compose)
export PORT_PIN=10000
[[ "$(_port_roles other)" == PORT_LINK ]] || fail "phantom role detected"
prepare_ports
[[ "$PORT_PROXY0" != 0 && "$PORT_PROXY1" != 0 && "$PORT_PROXY0" != "$PORT_PROXY1" && "$PORT_PIN" == 10000 ]] || fail "duplicate publications or override lost"
# shellcheck disable=SC2153
[[ "$PORT_LINK" -ge "$low" && "$PORT_LINK" -le "$high" ]] || fail "reservation outside range"
# Roles needed by generated files cannot be inferred from Compose.
(
    unset PORT_MANIFEST_PATH PORT_LINK PORT_PROXY0 PORT_PROXY1
    export PRERESERVE_ROLES="PORT_EARLY PORT_PIN PORT_LINK"
    export PORT_EARLY=0
    prepare_ports
    [[ "$PORT_EARLY" -ge "$low" && "$PORT_EARLY" -le "$high" && "$PORT_PIN" == 10000 ]] || fail "explicit reservation or pin lost"
    for role in PORT_EARLY PORT_PIN PORT_LINK; do
        [[ "$ROLES_PRERESERVED" == *" ${role} "* && " ${RESOLVED_PORTS[*]} " == *" ${!role} "* && " ${EXEMPT_PORTS[*]} " == *" ${!role} "* ]] || fail "reservation not tracked"
    done
    state="$PORT_EARLY $PORT_LINK $PORT_PROXY0 $PORT_PROXY1 $PORT_MANIFEST_PATH $ROLES_PRERESERVED $ROLES_PINNED ${RESOLVED_PORTS[*]} ${EXEMPT_PORTS[*]}"
    printf '[{"prepared":true}]\n' > "$PORT_MANIFEST_PATH"
    prepare_ports
    [[ "$state" == "$PORT_EARLY $PORT_LINK $PORT_PROXY0 $PORT_PROXY1 $PORT_MANIFEST_PATH $ROLES_PRERESERVED $ROLES_PINNED ${RESOLVED_PORTS[*]} ${EXEMPT_PORTS[*]}" ]] || fail "preparation is not idempotent"
    jq -e '.[0].prepared' "$PORT_MANIFEST_PATH" > /dev/null
)
printf '[]\n' > "$PORT_MANIFEST_PATH"
# Exercise multi-line resolution on Compose versions that retain both publications.
ROLES_PRERESERVED=" PORT_LINK "
RESOLVED_PORTS=(10000 "$PORT_LINK")
resolve_ports
[[ "$PORT_PROXY0" == "$first" && "$PORT_PROXY1" == "$second" ]] || fail "duplicate target roles collided"
check_published_ports
jq -e 'length == 3 and all(.[]; .allocated)' "$PORT_MANIFEST_PATH" > /dev/null

# A later `up` is not given the resolved ports, which have been released if
# the container is replaced, and the roles follow the ports Docker then picks.
EXEMPT_PORTS+=(10000)
link="$PORT_LINK"
compose_up -d
[[ "$(cat "$work/up")" == "0 0 10000 $link" ]] || fail "resolved ports given to a later up"
[[ "$PORT_PROXY0" == "$((low + 10))" && "$PORT_PROXY1" == "$((low + 11))" ]] || fail "roles not updated after a later up"
[[ "$PORT_PIN" == 10000 && "$PORT_LINK" == "$link" ]] || fail "pinned or reserved role changed by a later up"
rm "$work/up"
printf '[]\n' > "$PORT_MANIFEST_PATH"
resolve_ports
check_published_ports

# Compose versions emit either an array or one JSON object per line.
published="$(compose ps)"
compose_array () {
    if [[ "$1" == ps ]]; then
        printf '[%s]\n' "$published"
    else
        compose "$@"
    fi
}
DOCKER_COMPOSE=(compose_array)
check_published_ports
jq -e 'length == 3' "$PORT_MANIFEST_PATH" > /dev/null
RESOLVED_PORTS=("$first")
if check_published_ports; then fail "unallocated publication accepted"; fi
jq -e 'any(.[]; .allocated == false)' "$PORT_MANIFEST_PATH" > /dev/null
RESOLVED_PORTS=("$first" "$second" 10000)
EXEMPT_PORTS=()
if check_published_ports; then fail "non-ephemeral publication accepted"; fi

rm "$PORT_MANIFEST_PATH"
jq -n --argjson port "$first" '[{example:"a",service:"envoy",port:$port,target:80,proto:"tcp",allocated:true}]' > "$work/a.ports.json"
jq --argjson port "$third" 'map(.example="b" | .port=$port)' "$work/a.ports.json" > "$work/b.ports.json"
bash "$root/tools/check_port_manifests.sh" "$work/a.ports.json" "$work/b.ports.json"
jq 'map(.example="b" | .port=10000 | .allocated=false)' "$work/b.ports.json" > "$work/new"
mv "$work/new" "$work/b.ports.json"
if bash "$root/tools/check_port_manifests.sh" "$work/a.ports.json" "$work/b.ports.json"; then fail "invalid allocation accepted"; fi

# shellcheck disable=SC2016
valid='{"fixture.yaml":{"services":{"envoy":{"ports":["${PORT_A:-80}:80","127.0.0.1:${PORT_B:-81}:80/udp","[::1]:${PORT_C:-82}:80",{"published":"${PORT_D:-83}","target":80}]}}}}'
jq -f "$root/tools/lint_ports.jq" <<< "$valid"
if [[ -n "${1:-}" ]]; then
    jq -e 'keys | any(.[]; endswith("gzip/docker-compose.yaml"))
        and any(.[]; endswith("load-reporting-service/docker-compose.yaml"))' "$1" > /dev/null
fi
# shellcheck disable=SC2016
for bad in '"80:80"' '"127.0.0.1:80:80/tcp"' '"80"' '{"published":80,"target":80}' '"${SUPPORT_LEVEL:-80}:80"'; do
    if jq -f "$root/tools/lint_ports.jq" <<< "{\"bad.yaml\":{\"services\":{\"envoy\":{\"ports\":[$bad]}}}}"; then
        fail "lint accepted $bad"
    fi
done

# `retry` runs a command again until it passes, and records how many attempts it took.
export WAIT_FOR_LOG="$work/wait_for.tsv" RETRY_DELAY=0
attempts=0
passes_second_time () {
    ((++attempts))
    ((attempts >= 2))
}
retry 3 passes_second_time 2> /dev/null || fail "retry did not pass a command that passes when it is run again"
[[ "$attempts" == 2 ]] || fail "retry ran the command ${attempts} times, and not 2"
if retry 2 false 2> /dev/null; then fail "retry passed a command that always fails"; fi
# The attempts, the limit and the result: the seconds that it took are not the same every time.
[[ "$(cut -f3,5,6 "$WAIT_FOR_LOG" | tr '\t\n' ' ;')" == "2 3 ok;2 2 fail;" ]] \
    || fail "retry was not recorded: $(cat "$WAIT_FOR_LOG")"


# The build cache is only set for the examples that are named, and from a file.
(
    cd "$work"
    # shellcheck disable=SC2317
    compose () {
        echo '{"services":{"proxy":{"build":{"context":"."}},"envoy":{"build":{"context":".","dockerfile":"../shared/envoy/Dockerfile"}},"other":{"image":"x"}}}'
    }
    cat > build-cache.env <<'ENV'
EXAMPLES_BUILD_CACHE_FROM=gha
EXAMPLES_BUILD_CACHE_TO=gha
EXAMPLES_BUILD_CACHE_EXAMPLES="another fixture"
ENV
    set -a
    # shellcheck disable=SC1091
    . ./build-cache.env
    set +a
    override_envoy_version
    # The image that is Envoy and its config is built without it
    expected='{"services":{"envoy":{"build":{}},"proxy":{"build":{"cache_from":["type=gha,scope=fixture-proxy"],"cache_to":["type=gha,scope=fixture-proxy,mode=max,ignore-error=true"]}}}}'
    [[ "$(tail -n +2 "$ENVOY_VERSION_OVERRIDE" | jq -cS .)" == "$expected" ]] \
        || fail "build cache override: $(cat "$ENVOY_VERSION_OVERRIDE")"
    rm -f "$ENVOY_VERSION_OVERRIDE"
    # ... unless that is asked for. Each version of Envoy has its own.
    EXAMPLES_BUILD_CACHE_ENVOY=true EXAMPLES_BUILD_CACHE_TO="" ENVOY_VERSION=v1 override_envoy_version
    expected='{"services":{"envoy":{"build":{"args":{"ENVOY_VERSION":"v1"},"cache_from":["type=gha,scope=v1-fixture-envoy"]}},"proxy":{"build":{"args":{"ENVOY_VERSION":"v1"},"cache_from":["type=gha,scope=v1-fixture-proxy"]}}}}'
    [[ "$(tail -n +2 "$ENVOY_VERSION_OVERRIDE" | jq -cS .)" == "$expected" ]] \
        || fail "build cache override with Envoy: $(cat "$ENVOY_VERSION_OVERRIDE")"
    rm -f "$ENVOY_VERSION_OVERRIDE"
    # A directory is read from, and written to, as one: each image has its own in it.
    EXAMPLES_BUILD_CACHE_FROM=/cache EXAMPLES_BUILD_CACHE_TO=/cache override_envoy_version
    expected='{"services":{"envoy":{"build":{}},"proxy":{"build":{"cache_from":["type=local,src=/cache/fixture-proxy"],"cache_to":["type=local,dest=/cache/fixture-proxy,mode=max,ignore-error=true"]}}}}'
    [[ "$(tail -n +2 "$ENVOY_VERSION_OVERRIDE" | jq -cS .)" == "$expected" ]] \
        || fail "build cache override with a directory: $(cat "$ENVOY_VERSION_OVERRIDE")"
    rm -f "$ENVOY_VERSION_OVERRIDE"
    EXAMPLES_BUILD_CACHE_EXAMPLES="another"
    override_envoy_version
    [[ ! -e "$ENVOY_VERSION_OVERRIDE" ]] || fail "build cache set for an example that is not named"
)
