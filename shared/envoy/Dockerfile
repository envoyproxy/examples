ARG ENVOY_IMAGE=envoyproxy/envoy
# The version of Envoy, eg `v1.40.2`
ARG ENVOY_VERSION=dev
# The kind of image, eg `contrib`
ARG ENVOY_VARIANT=
# The snapshot of the package archives that packages are installed from, as
# `YYYYMMDDTHHMMSSZ`: any time that https://snapshot.ubuntu.com and
# https://snapshot.debian.org have. To update it, set it to a later time.
ARG APT_SNAPSHOT=20261113T000000Z


# https://github.com/envoyproxy/toolshed/tree/main/rust/healthcheck
FROM envoyproxy/toolshed:healthcheck-v0.0.1@sha256:121d302e4d4e4aa9996e1bae6651ce6f852510875e2fc243b2e9ebc818cef012 AS healthcheck


# What the images with a shell use to say whether Envoy is ready.
FROM scratch AS envoy-health
COPY --from=healthcheck /healthcheck /usr/local/bin/healthcheck
# A listener that says whether Envoy is ready, which it only accepts on once
# it has initialized. It is added to whatever the example configures, so that
# a health check asks nothing of the example's own listeners, and is not
# counted in its stats or its logs.
COPY <<EOF /etc/envoy-health.yaml
static_resources:
  listeners:
  - name: health
    address:
      pipe:
        path: "@envoy-health"
    filter_chains:
    - filters:
      - name: envoy.filters.network.http_connection_manager
        typed_config:
          "@type": type.googleapis.com/envoy.extensions.filters.network.http_connection_manager.v3.HttpConnectionManager
          stat_prefix: health
          route_config: {}
          http_filters:
          - name: envoy.filters.http.health_check
            typed_config:
              "@type": type.googleapis.com/envoy.extensions.filters.http.health_check.v3.HealthCheck
              pass_through_mode: false
          - name: envoy.filters.http.router
            typed_config:
              "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
EOF
COPY <<EOF /etc/healthcheck.yaml
checks:
  ready:
    http:
      unix: "@envoy-health"
      path: /ready
EOF


# An Envoy image with a shell, for the examples that run something other than
# Envoy in the container.
FROM ${ENVOY_IMAGE}:${ENVOY_VARIANT:+${ENVOY_VARIANT}-}${ENVOY_VERSION} AS envoy-shell
ARG ENVOY_CONFIG=envoy.yaml
ENV ENVOY_CONFIG="$ENVOY_CONFIG"
COPY --chmod=777 "$ENVOY_CONFIG" /etc/envoy.yaml
COPY --from=envoy-health /usr/local/bin/healthcheck /usr/local/bin/healthcheck
COPY --from=envoy-health /etc/ /etc/
# Envoy can be some time initializing, eg where it waits on a control plane,
# and is only unhealthy if it is not ready after that.
HEALTHCHECK \
    --interval=1s \
    --timeout=1s \
    --start-period=30s \
    --retries=3 \
    CMD ["/usr/local/bin/healthcheck", "ready"]
CMD ["/bin/sh", "-c", "exec /usr/local/bin/envoy -c /etc/envoy.yaml --config-yaml \"$(cat /etc/envoy-health.yaml)\""]


# The same, with `curl`, for the examples that make requests from the
# container. It is installed when the image is built, so this is only for the
# examples that need it.
FROM ${ENVOY_IMAGE}:${ENVOY_VARIANT:+${ENVOY_VARIANT}-}${ENVOY_VERSION} AS envoy-curl
ENV DEBIAN_FRONTEND=noninteractive
RUN { echo 'Acquire::Retries "5";'; \
      echo 'Acquire::Retries::Delay::Maximum "30";'; \
      echo 'Acquire::http::Timeout "60";'; \
      echo 'Acquire::https::Timeout "60";'; } > /etc/apt/apt.conf.d/80-retries
# Packages are installed from a snapshot of the archive, and not from its
# mirrors: what is installed is then the same for every build, and a build does
# not need the mirrors to be there.
ARG APT_SNAPSHOT
RUN for sources in /etc/apt/sources.list /etc/apt/sources.list.d/*.sources /etc/apt/sources.list.d/*.list; do \
        if [ -e "$sources" ]; then \
            sed -i -E \
                -e "s#https?://(archive|security)\.ubuntu\.com/ubuntu/?#https://snapshot.ubuntu.com/ubuntu/${APT_SNAPSHOT}/#g" \
                -e "s#https?://ports\.ubuntu\.com/ubuntu-ports/?#https://snapshot.ubuntu.com/ubuntu/${APT_SNAPSHOT}/#g" \
                -e "s#https?://deb\.debian\.org/debian-security/?#http://snapshot.debian.org/archive/debian-security/${APT_SNAPSHOT}/#g" \
                -e "s#https?://deb\.debian\.org/debian/?#http://snapshot.debian.org/archive/debian/${APT_SNAPSHOT}/#g" \
                "$sources"; \
        fi; \
    done \
    && echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/80-snapshot
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
    && echo 'Binary::apt::APT::Keep-Downloaded-Packages "true";' | tee /etc/apt/apt.conf.d/keep-cache \
    && apt-get update -y \
    && apt-get install --no-install-recommends -y curl
ARG ENVOY_CONFIG=envoy.yaml
ENV ENVOY_CONFIG="$ENVOY_CONFIG"
COPY --chmod=777 "$ENVOY_CONFIG" /etc/envoy.yaml
COPY --from=envoy-health /usr/local/bin/healthcheck /usr/local/bin/healthcheck
COPY --from=envoy-health /etc/ /etc/
# Envoy can be some time initializing, eg where it waits on a control plane,
# and is only unhealthy if it is not ready after that.
HEALTHCHECK \
    --interval=1s \
    --timeout=1s \
    --start-period=30s \
    --retries=3 \
    CMD ["/usr/local/bin/healthcheck", "ready"]
CMD ["/bin/sh", "-c", "exec /usr/local/bin/envoy -c /etc/envoy.yaml --config-yaml \"$(cat /etc/envoy-health.yaml)\""]


# The default: a distroless image, which has Envoy in it and nothing else.
FROM ${ENVOY_IMAGE}:${ENVOY_VARIANT:+${ENVOY_VARIANT}-}distroless-${ENVOY_VERSION} AS envoy-base
ARG ENVOY_CONFIG=envoy.yaml
# Some of the examples configure paths that are relative to this.
WORKDIR /
COPY --chmod=777 "$ENVOY_CONFIG" /etc/envoy.yaml
COPY --from=healthcheck /healthcheck /usr/local/bin/healthcheck
COPY <<EOF /etc/healthcheck.yaml
checks:
  ready:
    http:
      unix: "@envoy-health"
      path: /ready
EOF
HEALTHCHECK \
    --interval=1s \
    --timeout=1s \
    --start-period=30s \
    --retries=3 \
    CMD ["/usr/local/bin/healthcheck", "ready"]
# There is no shell to read a file with, so the health listener (the same one
# as in `/etc/envoy-health.yaml`, above) is written out here.
CMD ["-c", "/etc/envoy.yaml", "--config-yaml", "{\"static_resources\":{\"listeners\":[{\"name\":\"health\",\"address\":{\"pipe\":{\"path\":\"@envoy-health\"}},\"filter_chains\":[{\"filters\":[{\"name\":\"envoy.filters.network.http_connection_manager\",\"typed_config\":{\"@type\":\"type.googleapis.com/envoy.extensions.filters.network.http_connection_manager.v3.HttpConnectionManager\",\"stat_prefix\":\"health\",\"route_config\":{},\"http_filters\":[{\"name\":\"envoy.filters.http.health_check\",\"typed_config\":{\"@type\":\"type.googleapis.com/envoy.extensions.filters.http.health_check.v3.HealthCheck\",\"pass_through_mode\":false}},{\"name\":\"envoy.filters.http.router\",\"typed_config\":{\"@type\":\"type.googleapis.com/envoy.extensions.filters.http.router.v3.Router\"}}]}}]}]}]}}"]

FROM envoy-base AS envoy-admin
ARG ENVOY_ADMIN_PORT=10001
ENV ENVOY_ADMIN_PORT="$ENVOY_ADMIN_PORT"
# The prober takes nothing from the environment, so the port is written in.
COPY <<EOF /etc/healthcheck.yaml
checks:
  ready:
    all:
    - http:
        port: ${ENVOY_ADMIN_PORT}
        path: /ready
    - http:
        port: ${ENVOY_ADMIN_PORT}
        path: /stats?filter=listener_manager.workers_started
        body_contains: "listener_manager.workers_started: 1"
EOF
HEALTHCHECK \
    --interval=1s \
    --timeout=1s \
    --start-period=1s \
    --retries=3 \
    CMD ["/usr/local/bin/healthcheck", "ready"]

FROM envoy-curl AS envoy-fault-injection
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update -y \
    && apt-get install --no-install-recommends -y tree
COPY enable_delay_fault_injection.sh disable_delay_fault_injection.sh enable_abort_fault_injection.sh disable_abort_fault_injection.sh send_request.sh /


FROM envoy-curl AS envoy-jaeger-native
#
# for discussion on jaeger binary compatibility, and the source of the file, see here:
#  https://github.com/envoyproxy/envoy/issues/11382#issuecomment-638012072
#
RUN echo "4a7d17d4724ee890490bcd6cfdedb12a02316a3d33214348d30979abd201f1ca /usr/local/lib/libjaegertracing_plugin.so" > /tmp/checksum \
         && curl --fail --retry 5 --retry-all-errors --retry-delay 2 -Lso /tmp/jaeger.tar.gz https://github.com/envoyproxy/misc/releases/download/jaegertracing-plugin/jaegertracing-plugin-centos.tar.gz \
         && tar zxf /tmp/jaeger.tar.gz -C /usr/local/lib \
         && rm /tmp/jaeger.tar.gz \
         && mv /usr/local/lib/libjaegertracing.so.0.4.2 /usr/local/lib/libjaegertracing_plugin.so \
         && sha256sum -c /tmp/checksum \
         && rm /tmp/checksum


FROM envoy-curl AS envoy-load-balancing
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update -y \
    && apt-get install --no-install-recommends -y python3
COPY ./client.py /client.py
EXPOSE 8001


FROM envoy-base AS envoy-double-proxy-base
COPY --chmod=777 ./certs/ca.crt /certs/cacert.pem


FROM envoy-double-proxy-base AS envoy-double-proxy-frontend
COPY  --chmod=777 ./certs/postgres-frontend.example.com.crt /certs/clientcert.pem
COPY  --chmod=777 ./certs/example.com.key /certs/clientkey.pem


FROM envoy-double-proxy-base AS envoy-double-proxy-backend
COPY --chmod=777 ./certs/postgres-backend.example.com.crt /certs/servercert.pem
COPY --chmod=777 ./certs/example.com.key /certs/serverkey.pem


FROM envoy-base AS envoy-certs
COPY --chmod=777 ./certs /certs


FROM envoy-base AS envoy-lua
ADD  --chmod=777 ./lib/mylibrary.lua /lib/mylibrary.lua


FROM envoy-base AS envoy-go
ENV GODEBUG=cgocheck=0
COPY --chmod=777 ./lib/simple.so /lib/simple.so


FROM envoy-shell AS envoy-ext_authz
COPY --chmod=777 ./config /etc/envoy-config
COPY --chmod=777 ./run_envoy.sh /run_envoy.sh
CMD ["/bin/sh", "/run_envoy.sh"]


FROM envoy-shell AS envoy-dynamic-fs
COPY --chmod=777 ./configs /var/lib/envoy


FROM envoy-base
