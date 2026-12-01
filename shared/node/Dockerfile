# https://github.com/envoyproxy/toolshed/tree/main/rust/healthcheck
FROM envoyproxy/toolshed:healthcheck-v0.0.1@sha256:121d302e4d4e4aa9996e1bae6651ce6f852510875e2fc243b2e9ebc818cef012 AS healthcheck


FROM node:26.13-bookworm-slim@sha256:5df79989ed685e09f0a98019db4cebfb22fb9df1a53c0161664a011f7ff6b0f1 AS node-base
# node >=26 ships neither yarn nor corepack; the project is yarn-classic (yarn.lock v1).
RUN npm install -g yarn@1.22.22


FROM node-base AS node-http-auth
ARG NODE_APP=.
ARG NODE_APP_NAME=http-service/server
# Add an env to save ARG
ENV NODE_APP_PATH "/app/${NODE_APP_NAME}"
COPY "$NODE_APP" /app
# Dont use exec form to interpolate correctly
CMD node $NODE_APP_PATH


FROM scratch AS app-deps-src


FROM node-base AS yarn
ARG SERVICE_PORT=3000
ENV DEBIAN_FRONTEND=noninteractive \
    SERVICE_PORT=$SERVICE_PORT
COPY --chmod=755 ./scripts/entrypoint.sh /entrypoint.sh
COPY --chmod=755 ./scripts/build.sh /usr/local/bin/build.sh
COPY --chmod=755 ./scripts/dev.sh /usr/local/bin/dev.sh
COPY --chmod=644 ./routes.jq /usr/local/share/routes.jq
RUN { echo 'Acquire::Retries "5";'; \
      echo 'Acquire::Retries::Delay::Maximum "30";'; \
      echo 'Acquire::http::Timeout "60";'; \
      echo 'Acquire::https::Timeout "60";'; } > /etc/apt/apt.conf.d/80-retries
RUN apt-get update \
    && apt-get install -y --no-install-recommends gosu jq yq
# Dependencies are installed at build time, outside the bind-mounted /workspace.
# Supply package.json and yarn.lock with `additional_contexts: {app-deps-src: <path>}`
WORKDIR /opt/app
COPY --from=app-deps-src package.json yarn.lock ./
RUN yarn install --frozen-lockfile --non-interactive --network-timeout 600000 \
    && chmod -R a+rX /opt/app \
    && yarn cache clean
WORKDIR /
ENTRYPOINT ["/entrypoint.sh"]
CMD ["dev.sh"]
COPY --from=healthcheck /healthcheck /usr/local/bin/healthcheck
COPY <<EOF /etc/healthcheck.yaml
checks:
  ready:
    http:
      port: ${SERVICE_PORT}
EOF
HEALTHCHECK \
    --interval=1s \
    --timeout=2s \
    --start-period=5s \
    --retries=30 \
    CMD ["/usr/local/bin/healthcheck", "ready"]


FROM yarn AS yarn-routed
COPY --chmod=755 ./scripts/build-routed.sh /usr/local/bin/build.sh
