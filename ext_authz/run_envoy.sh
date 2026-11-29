#!/bin/sh

/usr/local/bin/envoy \
    -c "/etc/envoy-${FRONT_ENVOY_YAML}" \
    --config-yaml "$(cat /etc/envoy-health.yaml)" \
    --service-cluster front-proxy
