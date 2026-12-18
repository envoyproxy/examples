#!/bin/bash -e

# Compose files publish host ports as "${PORT_<ROLE>:-<default>}:<container>".
# Unless already set, every PORT_<ROLE> is set to 0 before `up` so Docker binds a free
# ephemeral host port, and `resolve_ports` reads the real port back and
# re-exports PORT_<ROLE> so that tests can use http://localhost:${PORT_<ROLE>}.
# Roles that are interpolated outside `ports:` (and so are needed before `up`)
# are instead pre-reserved by binding and releasing a free port.
# Set PRERESERVE_ROLES="PORT_PROXY PORT_DEV_PROXY" for roles needed in generated
# files before `up`; call prepare_ports before generating those files.
# Multiple publications of one target are also pre-reserved: Compose merges
# identical host-port-0 mappings during interpolation.
# Set PORT_PROXY=10000 ./verify.sh to pin a port locally.
# An example that brings services up again itself (to restart, rebuild or
# scale them) must use `compose_up` rather than calling `up` directly.
#
# This file is sourced on developer machines as well as in CI, so it must stay
# bash 3.2 compatible (macOS): no mapfile, associative arrays, or [[ -v ]].

DELAY="${DELAY:-0}"
DOCKER_NO_PULL="${DOCKER_NO_PULL:-}"
MANUAL="${MANUAL:-}"
NAME="${NAME:-}"
PATHS="${PATHS:-.}"
UPARGS="${UPARGS:-}"
# The version of Envoy to run the example with, if not its default, eg `dev`
# or `v1.40.2`
ENVOY_VERSION="${ENVOY_VERSION:-}"
# The build cache of the images of an example can be read from, and written to,
# a cache that is kept between runs.
#
# - `EXAMPLES_BUILD_CACHE_FROM`, `EXAMPLES_BUILD_CACHE_TO`: where to read it
#   from, and where to write it to. `gha`, for the cache of GitHub Actions, or a
#   repository of a registry, eg `ghcr.io/envoyproxy/examples-build-cache`.
# - `EXAMPLES_BUILD_CACHE_EXAMPLES`: the names of the examples to do so for.
#   The others are built without it.
# - `EXAMPLES_BUILD_CACHE_ENVOY`: set this for the images that are Envoy and its
#   config to be built with it too. They are not otherwise: there is nothing in
#   them that takes long to build, and where Envoy is not the same from one run
#   to the next, as where it is built, they would be written again by each.
#
# `EXAMPLES_BUILD_CACHE_ENV` is a file that sets these, and what BuildKit needs
# to use the cache (for `gha`: `ACTIONS_RUNTIME_TOKEN`, `ACTIONS_RESULTS_URL`).
# It is a file so that what it sets is not of the environment of the test: a
# token is not the same for every run, and the result of an example is not
# cached for one.
EXAMPLES_BUILD_CACHE_ENV="${EXAMPLES_BUILD_CACHE_ENV:-}"
if [[ -n "$EXAMPLES_BUILD_CACHE_ENV" && -r "$EXAMPLES_BUILD_CACHE_ENV" ]]; then
    set -a
    # shellcheck disable=SC1090
    . "$EXAMPLES_BUILD_CACHE_ENV"
    set +a
fi
EXAMPLES_BUILD_CACHE_FROM="${EXAMPLES_BUILD_CACHE_FROM:-}"
EXAMPLES_BUILD_CACHE_TO="${EXAMPLES_BUILD_CACHE_TO:-}"
EXAMPLES_BUILD_CACHE_EXAMPLES="${EXAMPLES_BUILD_CACHE_EXAMPLES:-}"
EXAMPLES_BUILD_CACHE_ENVOY="${EXAMPLES_BUILD_CACHE_ENVOY:-}"
ENVOY_VERSION_OVERRIDE=docker-compose.override.yaml
ENVOY_VERSION_OVERRIDE_MARK="# Written by verify-common.sh for ENVOY_VERSION"
# Set this for an example with a service that cannot be healthy when it starts.
UPNOWAIT="${UPNOWAIT:-}"
ENVOY_EXAMPLES_DEBUG="${ENVOY_EXAMPLES_DEBUG:-}"


if [[ -n "$DOCKER_COMPOSE" ]]; then
    read -ra DOCKER_COMPOSE <<< "$DOCKER_COMPOSE"
else
    DOCKER_COMPOSE=(docker compose)
fi

run_log () {
    echo -e "\n> [${NAME}] ${*}"
}

PORT_ROLE_RE='\$\{PORT_[A-Z0-9_]+'
RESOLVED_PORTS=()
EXEMPT_PORTS=()
# Space-delimited set of the roles that Docker picked a port for at `up`
EPHEMERAL_ROLES=" "

_compose_config_json () {
    "${DOCKER_COMPOSE[@]}" config --no-interpolate --format json
}

# Print the PORT_* roles referenced anywhere in the compose config
# (arg 1: "ports" for host port publications only, "other" for the rest)
_port_roles () {
    local filter
    case "$1" in
        ports)
            filter='[.services[]?.ports[]? | if type == "object" then .published else . end | strings] | tostring'
            ;;
        *)
            filter='del(.services[]?.ports) | tostring'
            ;;
    esac
    _compose_config_json | jq -r "$filter" | grep -oE "$PORT_ROLE_RE" | sed 's/^${//' | sort -u || true
}

_port_bindings () {
    _compose_config_json | jq -c '
        .services | to_entries[] | .key as $svc
        | (.value.ports // [])[]
        | if type == "object"
          then [(.published // ""), (.target | tostring), (.protocol // "tcp")]
          else (capture("^(?<p>.*):(?<t>[0-9]+)(/(?<proto>[a-z]+))?$")
                | [.p, .t, (.proto // "tcp")])
          end
        | select(.[0] | test("\\$\\{PORT_[A-Z0-9_]+"))
        | [(.[0] | capture("\\$\\{(?<role>PORT_[A-Z0-9_]+)").role), $svc, .[1], .[2]]'
}

reserve_port () {
    command -v python3 > /dev/null || {
        echo "ERROR: reserve_port requires python3" >&2
        return 1
    }
    # The port is free from when it is released here until the example binds it,
    # so it is taken from below the ephemeral range: Docker picks the ports of
    # the examples that run alongside from that range, and could pick this one.
    python3 -c '
import random
import socket

try:
    with open("/proc/sys/net/ipv4/ip_local_port_range") as f:
        low = int(f.read().split()[0])
except OSError:
    low = 32768
ports = list(range(20000, low))
random.shuffle(ports)
# Port 0, any free port, if the ephemeral range leaves none below it
for port in ports + [0]:
    s = socket.socket()
    try:
        s.bind(("", port))
    except OSError:
        continue
    print(s.getsockname()[1])
    s.close()
    break
'
}

# True if the variable named by $1 is set (possibly empty). bash 3.2 has no [[ -v ]].
_is_set () {
    [[ -n "${!1+x}" ]]
}

prepare_ports () {
    [[ -n "${PORT_MANIFEST_PATH:-}" ]] && return 0
    local paths path role roles reserved=() other port
    read -ra reserved <<< "${PRERESERVE_ROLES:-}"
    read -ra paths <<< "$(echo "$PATHS" | tr ',' ' ')"
    RESOLVED_PORTS=()
    EXEMPT_PORTS=()
    ROLES_PRERESERVED=" "
    ROLES_PINNED=" "
    mkdir -p "${PORT_MANIFEST_DIR:-${TEST_UNDECLARED_OUTPUTS_DIR:-/tmp}}" || return 1
    PORT_MANIFEST_PATH="$(cd "${PORT_MANIFEST_DIR:-${TEST_UNDECLARED_OUTPUTS_DIR:-/tmp}}" && pwd)/${NAME}.ports.json"
    printf '[]\n' > "$PORT_MANIFEST_PATH"
    roles=()
    # Role names are [A-Z0-9_]+ so whitespace splitting is safe.
    for path in "${paths[@]}"; do
        pushd "$path" > /dev/null || return 1
        read -ra other <<< "$(_port_roles other | tr '\n' ' ')"
        reserved+=("${other[@]}")
        read -ra other <<< "$(_port_bindings | jq -sr 'group_by(.[1:])[] | select(length > 1) | .[][0]' | tr '\n' ' ')"
        reserved+=("${other[@]}")
        read -ra other <<< "$(_port_roles ports | tr '\n' ' ')"
        roles+=("${other[@]}")
        popd > /dev/null || return 1
    done
    # A role may be in both roles (published) and reserved (pre-reserved);
    # one already set non-zero is pinned and wins over ephemeral allocation
    # and pre-reservation.
    for role in $(printf '%s\n' "${roles[@]}" | sort -u); do
        [[ -n "$role" ]] || continue
        if _is_set "$role" && [[ "${!role}" != 0 ]]; then
            ROLES_PINNED+="${role} "
            EXEMPT_PORTS+=("${!role}")
            RESOLVED_PORTS+=("${!role}")
        elif ! _is_set "$role"; then
            export "${role}=0"
        fi
    done
    for role in $(printf '%s\n' "${reserved[@]}" | sort -u); do
        [[ -n "$role" ]] || continue
        if [[ "$ROLES_PINNED" != *" ${role} "* ]]; then
            if ! _is_set "$role" || [[ "${!role}" == 0 ]]; then
                port=$(reserve_port) || return 1
                export "${role}=${port}"
            fi
        fi
        ROLES_PRERESERVED+="${role} "
        RESOLVED_PORTS+=("${!role}")
        EXEMPT_PORTS+=("${!role}")
        run_log "Pre-reserved ${role}=${!role}"
    done
}

# Map each published ${PORT_<ROLE>} to its actual host port, and re-export it
resolve_ports () {
    local role service target proto host_port lines candidates candidate key
    # Space-delimited set of "service:target/proto:port" already claimed
    # (no associative arrays in bash 3.2).
    local used=" "
    lines=$(_port_bindings | jq -r '@tsv') || return 1
    while IFS=$'\t' read -r role service target proto; do
        [[ -n "$role" ]] || continue
        if [[ "$ROLES_PRERESERVED" == *" ${role} "* || "$ROLES_PINNED" == *" ${role} "* ]]; then
            used+="${service}:${target}/${proto}:${!role} "
        fi
    done <<< "$lines"
    while IFS=$'\t' read -r role service target proto; do
        [[ -n "$role" ]] || continue
        if [[ "$ROLES_PRERESERVED" == *" ${role} "* || "$ROLES_PINNED" == *" ${role} "* ]]; then
            continue
        fi
        candidates=$("${DOCKER_COMPOSE[@]}" port --protocol "$proto" "$service" "$target") || return 1
        host_port=""
        # Consume distinct publications in order, ignoring duplicate IPv4/IPv6 bindings.
        while read -r candidate; do
            candidate="${candidate##*:}"
            key="${service}:${target}/${proto}:${candidate}"
            [[ "$used" == *" ${key} "* ]] && continue
            host_port="$candidate"
            break
        done <<< "$candidates"
        if [[ ! "$host_port" =~ ^[0-9]+$ ]]; then
            echo "ERROR: could not resolve host port for ${role} (${service}:${target}/${proto})" >&2
            return 1
        fi
        export "${role}=${host_port}"
        [[ "$EPHEMERAL_ROLES" == *" ${role} "* ]] || EPHEMERAL_ROLES+="${role} "
        used+="${service}:${target}/${proto}:${host_port} "
        RESOLVED_PORTS+=("$host_port")
        run_log "Resolved ${role}=${host_port} (${service}:${target}/${proto})"
    done <<< "$lines"
}

# Run a command with the ephemeral roles as they were at `up`, ie 0.
with_unresolved_ports () {
    (
        for role in $EPHEMERAL_ROLES; do
            export "${role}=0"
        done
        "${@}"
    )
}

# `up` services of an example that is already up, eg after stopping or
# rebuilding them, or to scale them.
#
# Compose must not be given the resolved ports for this. A container that is
# still running would be recreated, as its ports have changed from 0, and any
# container that is (re)created would be pinned to a port that was released
# when the old one stopped, which something else may since have taken.
# Docker picks the ports again instead, and the roles are updated to match.
compose_up () {
    with_unresolved_ports "${DOCKER_COMPOSE[@]}" up "${@}" || return 1
    resolve_ports || return 1
    check_published_ports
}

# Record all publications, then reject unallocated ports, and ports which are
# neither ephemeral nor reserved or pinned.
check_published_ports () {
    local published manifest low high
    published=$("${DOCKER_COMPOSE[@]}" ps --format json) || return 1
    manifest=$(jq -s --arg example "$NAME" --arg ports " ${RESOLVED_PORTS[*]} " '
        [.. | objects | select(has("Publishers")) | .Service as $service
         | .Publishers[]? | select(.PublishedPort != null and .PublishedPort != 0)
         | .PublishedPort as $port
         | {example: $example, service: $service, port: .PublishedPort,
            target: .TargetPort, proto: .Protocol,
            allocated: ($ports | contains(" \($port) "))}]
    ' <<< "$published") || return 1
    manifest=$(jq -s --arg ports " ${RESOLVED_PORTS[*]} " --arg exempt " ${EXEMPT_PORTS[*]} " '
        add | unique_by([.example, .service, .port, .target, .proto])
        | map(.port as $port
              | .allocated = ($ports | contains(" \($port) "))
              | .reserved = ($exempt | contains(" \($port) ")))
    ' \
        "$PORT_MANIFEST_PATH" <(printf '%s\n' "$manifest")) || return 1
    printf '%s\n' "$manifest" > "$PORT_MANIFEST_PATH"
    if ! jq -e 'all(.[]; .allocated)' "$PORT_MANIFEST_PATH" > /dev/null; then
        echo "ERROR: ${NAME} publishes unallocated ports; see ${PORT_MANIFEST_PATH}" >&2
        return 1
    fi
    if [[ -r /proc/sys/net/ipv4/ip_local_port_range ]]; then
        read -r low high < /proc/sys/net/ipv4/ip_local_port_range
        if ! jq -e --argjson low "$low" --argjson high "$high" --arg exempt " ${EXEMPT_PORTS[*]} " '
            all(.[]; .port as $port | (.port >= $low and .port <= $high)
                or ($exempt | contains(" \($port) ")))
        ' "$PORT_MANIFEST_PATH" > /dev/null; then
            echo "ERROR: ${NAME} publishes ports outside ${low}-${high}; see ${PORT_MANIFEST_PATH}" >&2
            return 1
        fi
    fi
}

# Give every image that the example builds the version of Envoy that was asked
# for. Compose reads the override without being told to, so this also holds for
# anything that an example does with Compose itself.
_is_envoy_version_override () {
    [[ -e "$ENVOY_VERSION_OVERRIDE" ]] \
        && [[ "$(head -n 1 "$ENVOY_VERSION_OVERRIDE")" == "$ENVOY_VERSION_OVERRIDE_MARK" ]]
}

override_envoy_version () {
    local cache_from="$EXAMPLES_BUILD_CACHE_FROM" cache_to="$EXAMPLES_BUILD_CACHE_TO" override
    if [[ " ${EXAMPLES_BUILD_CACHE_EXAMPLES} " != *" ${NAME} "* ]]; then
        cache_from=""
        cache_to=""
    fi
    # One that was left by a run that was stopped before it could clean up
    if _is_envoy_version_override; then
        rm -f "$ENVOY_VERSION_OVERRIDE"
    fi
    [[ -n "${ENVOY_VERSION}${cache_from}${cache_to}" ]] || return 0
    if [[ -e "$ENVOY_VERSION_OVERRIDE" ]]; then
        echo "ERROR: ${ENVOY_VERSION_OVERRIDE} exists, and would be replaced to set ENVOY_VERSION" >&2
        return 1
    fi
    # Each image has a build cache of its own: a scope of the cache of GitHub
    # Actions, or a tag of the repository. It is never what fails a build.
    override=$(
        "${DOCKER_COMPOSE[@]}" config --no-interpolate --format json \
            | jq --arg version "$ENVOY_VERSION" \
                 --arg name "$NAME" \
                 --arg cache_from "$cache_from" \
                 --arg cache_to "$cache_to" \
                 --arg cache_envoy "$EXAMPLES_BUILD_CACHE_ENVOY" '
                # An image that is Envoy and its config is only built with the cache
                # if that is asked for.
                def envoy:
                    $cache_envoy == ""
                    and ((.value.build.dockerfile // "") | endswith("_shared/envoy/Dockerfile"));
                # The images are not the same for each version of Envoy that the
                # examples are run with, so each has its own.
                def id($service):
                    "\(if $version != "" then "\($version)-" else "" end)\($name)-\($service)";
                def cache($where; $service):
                    if $where == "gha" then "type=gha,scope=\(id($service))"
                    else "type=registry,ref=\($where):\(id($service))" end;
                {services: (
                    .services
                    | with_entries(
                        select(.value.build)
                        | .key as $service
                        | .value = {build: (
                            (if $version != "" then {args: {ENVOY_VERSION: $version}} else {} end)
                            + (if $cache_from != "" and (envoy | not) then
                                 {cache_from: [cache($cache_from; $service)]}
                               else {} end)
                            + (if $cache_to != "" and (envoy | not) then
                                 {cache_to: ["\(cache($cache_to; $service)),mode=max,ignore-error=true"]}
                               else {} end))}))}') || return 1
    printf '%s\n%s\n' "$ENVOY_VERSION_OVERRIDE_MARK" "$override" > "$ENVOY_VERSION_OVERRIDE"
}

# Where the output of the builds is turned off, as it is in CI where there is a
# lot of it, keep it and show it if the services cannot be brought up, as it
# says why.
_up_with_build_output () {
    local log status=0
    if [[ "${BUILDKIT_PROGRESS:-}" != quiet && "${COMPOSE_PROGRESS:-}" != quiet ]]; then
        "${DOCKER_COMPOSE[@]}" "${@}"
        return
    fi
    log="$(mktemp)"
    # Compose's own setting wins over BuildKit's, so both are needed.
    COMPOSE_PROGRESS=plain BUILDKIT_PROGRESS=plain "${DOCKER_COMPOSE[@]}" "${@}" > "$log" 2>&1 || status=$?
    if [[ "$status" != 0 ]]; then
        cat "$log"
    elif [[ "${COMPOSE_PROGRESS:-}" != quiet ]]; then
        # What there would have been without the builds
        grep -v '^#[0-9]' "$log" | cat -s || true
    fi
    rm -f "$log"
    return "$status"
}

# Run a command up to a number of times, until it passes.
#
# This is for what fails for reasons that are not of the example, and passes when
# it is run again: what is pulled or downloaded when the images are built. Docker
# does not retry a download of a build (`ADD <url>`).
#
# It is recorded as a `wait_for` is, so that what needed more than one attempt
# can be seen.
retry () {
    # The command is run in this shell, so these are named so as not to be its variables.
    local _retry_attempt=1 _retry_attempts="$1" _retry_start="$SECONDS" _retry_status=0
    local _retry_caller="${BASH_SOURCE[1]##*/}:${BASH_LINENO[0]}"
    shift
    while :; do
        _retry_status=0
        "${@}" || _retry_status=$?
        if [[ "$_retry_status" == 0 ]]; then
            _wait_for_record "$_retry_caller" "$_retry_attempt" "$((SECONDS - _retry_start))" "$_retry_attempts" ok
            return 0
        fi
        if ((_retry_attempt >= _retry_attempts)); then
            echo "ERROR: failed (${_retry_attempt}/${_retry_attempts}): ${*}" >&2
            _wait_for_record "$_retry_caller" "$_retry_attempt" "$((SECONDS - _retry_start))" "$_retry_attempts" fail
            return "$_retry_status"
        fi
        echo "WARNING: failed (${_retry_attempt}/${_retry_attempts}), trying again in ${RETRY_DELAY:-10}s: ${*}" >&2
        sleep "${RETRY_DELAY:-10}"
        ((_retry_attempt++))
    done
}

bring_up_example_stack () {
    local args path up_args wait_arg
    args=("${UPARGS[@]}")
    path="$1"
    wait_arg="--wait"
    if [[ -n "$UPNOWAIT" ]]; then
        wait_arg=""
    fi
    read -ra up_args <<< "up --quiet-pull --pull missing --build ${wait_arg} -d ${args[*]}"

    override_envoy_version || return 1
    if [[ -z "$DOCKER_NO_PULL" ]]; then
        run_log "Pull the images ($path)"
        retry 3 "${DOCKER_COMPOSE[@]}" pull -q || :
        echo
    fi
    # The images are built before the services are brought up, so that the build
    # can be tried again: it is where what is not of the example can fail.
    run_log "Build the images ($path)"
    retry 3 _up_with_build_output build || return 1
    run_log "Bring up services ($path)"
    _up_with_build_output "${up_args[@]}" || return 1

    if [[ -n "$ENVOY_EXAMPLES_DEBUG" ]]; then
        echo "----------------------------------------------"
        docker system df -v
        echo
        sudo du -ch / | grep "[0-9]G"
        echo
        df -h
        echo
        echo "----------------------------------------------"
    fi
    echo
    resolve_ports || return 1
}

bring_up_example () {
    local path paths
    read -ra paths <<< "$(echo "$PATHS" | tr ',' ' ')"

    prepare_ports || return 1
    for path in "${paths[@]}"; do
        pushd "$path" > /dev/null || return 1
        bring_up_example_stack "$path" || {
            echo "ERROR: starting ${NAME} ${path}" >&2
            popd > /dev/null
            return 1
        }
        check_published_ports || {
            popd > /dev/null
            return 1
        }
        popd > /dev/null || return 1
    done
    if [[ "$DELAY" -ne "0" ]]; then
        run_log "Snooze for ${DELAY} while ${NAME} gets started"
        sleep "$DELAY"
    fi
    if [[ -z "$ENVOY_EXAMPLES_DEBUG" ]]; then
        return
    fi
    for path in "${paths[@]}"; do
        pushd "$path" > /dev/null || return 1
        "${DOCKER_COMPOSE[@]}" ps
        "${DOCKER_COMPOSE[@]}" logs
        popd > /dev/null || return 1
    done
}

bring_down_example () {
    if [[ -n "$DEBUG_EXIT" ]]; then
        return
    fi
    local path paths
    read -ra paths <<< "$(echo "$PATHS" | tr ',' ' ')"
    for path in "${paths[@]}"; do
        pushd "$path" > /dev/null || return 1
        cleanup_stack "$path" || {
            echo "ERROR: cleanup ${NAME} ${path}" >&2
        }
        popd > /dev/null || {
            echo "BRING DOWN: ${path}" >&2
            return 1
        }
    done
}

cleanup_stack () {
    local path down_args
    path="$1"
    down_args=(--remove-orphans)

    if [[ -n "$DOCKER_RMI_CLEANUP" ]]; then
        down_args+=(--rmi all)
    fi

    # Remove sandbox volumes by default
    if [[ -z "$DOCKER_SAVE_VOLUMES" ]]; then
        down_args+=(--volumes)
    fi

    run_log "Cleanup ($path)"
    "${DOCKER_COMPOSE[@]}" down "${down_args[@]}"
    if _is_envoy_version_override; then
        rm -f "$ENVOY_VERSION_OVERRIDE"
    fi
}

debug_failure () {
    >&2 echo "FAILURE DEBUG"
    >&2 echo "DISK SPACE"
    df -h
    >&2 echo "DOCKER COMPOSE LOGS"
    "${DOCKER_COMPOSE[@]}" logs
    >&2 echo "DOCKER COMPOSE PS"
    "${DOCKER_COMPOSE[@]}" ps
}

cleanup () {
    local code="$?"

    if [[ "$code" -ne 0 ]]; then
        debug_failure
    fi

    bring_down_example

    if type -t finally &> /dev/null; then
        finally
    fi

    if [[ "$code" -ne 0 ]]; then
        run_log Failed
    else
        run_log Success
    fi
    echo
}

_curl () {
    local arg curl_command
    curl_command=(curl -s)
    if [[ ! "$*" =~ "-X" ]]; then
        curl_command+=(-X GET)
    fi
    for arg in "${@}"; do
        curl_command+=("$arg")
    done
    "${curl_command[@]}" || {
        echo "ERROR: curl (${curl_command[*]})" >&2
        return 1
    }
}

move_if_exists () {
    if [ -e "$1" ]; then
        mv -f "$1" "$2"
    else
        echo "Warning: $1 does not exist. Skipping move operation."
    fi
}

responds_with () {
    local expected response
    expected="$1"
    shift
    response=$(_curl "${@}")
    grep -Fs "$expected" <<< "$response" || {
        echo "ERROR: curl (${*})" >&2
        echo "EXPECTED:" >&2
        echo "$expected" >&2
        echo "RECEIVED:" >&2
        echo "$response" >&2
        return 1
    }
}

responds_without () {
    local expected response
    expected="$1"
    shift
    response=$(_curl "${@}")
    # shellcheck disable=2266
    grep -s "$expected" <<< "$response" | [[ "$(wc -l)" -eq 0 ]] || {
        echo "ERROR: curl (${*})" >&2
        echo "DID NOT EXPECT: $expected" >&2
        echo "RECEIVED:" >&2
        echo "$response" >&2
        return 1
    }
}

responds_with_header () {
    local expected response
    expected="$1"
    shift
    response=$(_curl --head "${@}")
    grep -s "$expected" <<< "$response"  || {
        echo "ERROR: curl (${*})" >&2
        echo "EXPECTED HEADER:" >&2
        echo "$expected" >&2
        echo "RECEIVED:" >&2
        echo "$response" >&2
        return 1
    }
}

responds_without_header () {
    local expected response
    expected="$1"
    shift
    response=$(_curl --head "${@}")
    # shellcheck disable=2266
    grep -s "$expected" <<< "$response" | [[ "$(wc -l)" -eq 0 ]] || {
        echo "ERROR: curl (${*})" >&2
        echo "DID NOT EXPECT HEADER: $expected" >&2
        echo "RECEIVED:" >&2
        echo "$response" >&2
        return 1
    }
}

# Record how long each wait_for took, as TSV:
#   name, caller, attempts, elapsed seconds, limit, result
# Attempts > 1 means the wait was needed; always 1 under load means it is a
# candidate for removal.
_wait_for_record () {
    local log="${WAIT_FOR_LOG:-${TEST_UNDECLARED_OUTPUTS_DIR:+${TEST_UNDECLARED_OUTPUTS_DIR}/${NAME}.wait_for.tsv}}"
    [[ -n "$log" ]] || return 0
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$NAME" "$@" >> "$log" || true
}

wait_for () {
    local i=1 returns=1 seconds="$1" start="$SECONDS"
    local caller="${BASH_SOURCE[1]##*/}:${BASH_LINENO[0]}"
    shift
    while ((i<=seconds)); do
        if "${@}" &> /dev/null; then
            returns=0
            break
        else
            sleep 1
            ((i++))
        fi
    done
    if [[ "$returns" != 0 ]]; then
        echo "Wait (${seconds}) failed: ${*}" >&2
        _wait_for_record "$caller" "$((i - 1))" "$((SECONDS - start))" "$seconds" fail
    else
        _wait_for_record "$caller" "$i" "$((SECONDS - start))" "$seconds" ok
    fi
    return "$returns"
}

debug_exit () {
    DEBUG_EXIT=1
    exit 0
}

trap 'cleanup' EXIT

if [[ -z "$NAME" ]]; then
    echo "ERROR: You must set the '$NAME' variable before sourcing this script" >&2
    exit 1
fi

if [[ -z "$MANUAL" ]]; then
    bring_up_example
fi


# These allow the functions to be used in subshells, e.g. in `wait_for`
export -f responds_with
export -f responds_without
export -f responds_with_header
export -f responds_without_header
export -f _curl
