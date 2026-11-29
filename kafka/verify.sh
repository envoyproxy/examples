#!/bin/bash -e

export NAME=kafka

# Explicitly specified the service want to start, since the `kafka-client` is expected to
# not start.
UPARGS="proxy kafka-server zookeeper"

# shellcheck source=verify-common.sh
. "$(dirname "${BASH_SOURCE[0]}")/../verify-common.sh"

kafka_client () {
    "${DOCKER_COMPOSE[@]}" run --rm kafka-client "$@"
}

TOPIC="envoy-kafka-broker"

MESSAGE="Welcome to Envoy and Kafka broker filter!"

run_log "Create a Kafka topic"
# the proxy has no healthcheck; retry the first broker call until envoy and the
# upstream broker are both serving (--if-not-exists keeps the retry idempotent).
wait_for 30 kafka_client kafka-topics --bootstrap-server proxy:10000 --create --topic "$TOPIC" --if-not-exists

run_log "Check the Kafka topic"
kafka_client kafka-topics --bootstrap-server proxy:10000 --list | grep $TOPIC

run_log "Send a message using the Kafka producer"
kafka_client /bin/bash -c " \
    echo $MESSAGE \
    | kafka-console-producer --request-required-acks 1 --broker-list proxy:10000 --topic $TOPIC"

run_log "Receive a message using the Kafka consumer"
kafka_client kafka-console-consumer --bootstrap-server proxy:10000 --topic $TOPIC --from-beginning --max-messages 1 | grep "$MESSAGE"

run_log "Check admin kafka_broker stats"

# This function verifies whether a given metric exists and has a value > 0.
has_metric_with_at_least_1 () {
    local stat response value
    stat="$1"
    shift
    response=$(_curl "http://localhost:${PORT_ADMIN}/stats?filter=${stat}")
    # Extract number from rows like 'kafka.kafka_broker.request.api_versions_request: 123'.
    value=$(echo "${response}" | grep "${stat}:" | cut -f2 -d':' | tr -d ' ')
    re='^[0-9]+$'
    [[ ${value} =~ ${re} && ${value} -gt 0 ]] || {
        echo "ERROR: metric check for [${stat}]" >&2
        echo "EXPECTED: numeric value greater than 0" >&2
        echo "RECEIVED:" >&2
        echo "${response}" >&2
        return 1
    }
}

EXPECTED_BROKER_STATS=(
    "kafka.kafka_broker.request.api_versions_request"
    "kafka.kafka_broker.request.metadata_request"
    "kafka.kafka_broker.request.create_topics_request"
    "kafka.kafka_broker.request.produce_request"
    "kafka.kafka_broker.request.fetch_request"
    "kafka.kafka_broker.response.api_versions_response"
    "kafka.kafka_broker.response.metadata_response"
    "kafka.kafka_broker.response.create_topics_response"
    "kafka.kafka_broker.response.produce_response"
    "kafka.kafka_broker.response.fetch_response")
for stat in "${EXPECTED_BROKER_STATS[@]}"; do
    has_metric_with_at_least_1 "${stat}"
done

run_log "Check admin kafka_service stats"
EXPECTED_BROKER_STATS=(
    "cluster.kafka_service.max_host_weight: 1"
    "cluster.kafka_service.membership_healthy: 1"
    "cluster.kafka_service.membership_total: 1")
for stat in "${EXPECTED_BROKER_STATS[@]}"; do
    filter="$(echo "$stat" | cut -d: -f1)"
    responds_with \
        "$stat" \
        "http://localhost:${PORT_ADMIN}/stats?filter=${filter}"
done

run_log "Test consumer group coordination"
# Run a consumer in a group - it will timeout after 5s
# The timeout is expected since there are no new messages, so we ignore the exit code
kafka_client kafka-console-consumer --bootstrap-server proxy:10000 \
    --topic $TOPIC --group test-group --timeout-ms 5000 || true

run_log "Check consumer group metrics"
EXPECTED_GROUP_STATS=(
    "kafka.kafka_broker.request.find_coordinator_request"
    "kafka.kafka_broker.request.join_group_request"
    "kafka.kafka_broker.response.find_coordinator_response"
    "kafka.kafka_broker.response.join_group_response")
for stat in "${EXPECTED_GROUP_STATS[@]}"; do
    has_metric_with_at_least_1 "${stat}"
done

run_log "Test alter topic config"
kafka_client kafka-configs --bootstrap-server proxy:10000 \
    --alter --entity-type topics --entity-name $TOPIC \
    --add-config retention.ms=86400000

run_log "Check incremental_alter_configs metric"
has_metric_with_at_least_1 "kafka.kafka_broker.request.incremental_alter_configs_request"

run_log "Test add partitions"
kafka_client kafka-topics --bootstrap-server proxy:10000 \
    --alter --topic $TOPIC --partitions 3

run_log "Check create_partitions metric"
has_metric_with_at_least_1 "kafka.kafka_broker.request.create_partitions_request"

run_log "Test consumer with empty topic (long-polling behavior)"
EMPTY_TOPIC="empty-topic-test"

# Create a new empty topic
kafka_client kafka-topics --bootstrap-server proxy:10000 --create --topic $EMPTY_TOPIC

fetch_request_count () {
    local count
    count=$(_curl "http://localhost:${PORT_ADMIN}/stats?filter=kafka.kafka_broker.request.fetch_request" | grep "fetch_request:" | cut -f2 -d':' | tr -d ' ')
    echo "${count:-0}"
}

initial_fetch_count=$(fetch_request_count)
run_log "Initial fetch_request count: $initial_fetch_count"

# Try to consume from the empty topic. With no messages the consumer always
# times out, which is expected, but it has to have got as far as fetching
# before it does. On a busy machine it may not within 5s, so it is given
# longer until it has.
updated_fetch_count="$initial_fetch_count"
for timeout_ms in 5000 15000 45000; do
    kafka_client kafka-console-consumer --bootstrap-server proxy:10000 --topic $EMPTY_TOPIC --timeout-ms "$timeout_ms" || true
    updated_fetch_count=$(fetch_request_count)
    if [[ $updated_fetch_count -gt $initial_fetch_count ]]; then
        break
    fi
done
run_log "Updated fetch_request count: $updated_fetch_count"

# Verify that fetch requests increased (proving Envoy proxied the requests even though no data was returned)
if [[ $updated_fetch_count -gt $initial_fetch_count ]]; then
    run_log "SUCCESS: Fetch requests increased from $initial_fetch_count to $updated_fetch_count"
else
    echo "ERROR: Fetch requests did not increase (initial: $initial_fetch_count, updated: $updated_fetch_count)" >&2
    exit 1
fi

# Clean up the empty topic
kafka_client kafka-topics --bootstrap-server proxy:10000 --delete --topic $EMPTY_TOPIC

run_log "Test delete topic"
kafka_client kafka-topics --bootstrap-server proxy:10000 --delete --topic $TOPIC

run_log "Check delete_topics metric"
has_metric_with_at_least_1 "kafka.kafka_broker.request.delete_topics_request"
