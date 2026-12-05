# https://github.com/envoyproxy/toolshed/tree/main/rust/healthcheck
FROM envoyproxy/toolshed:healthcheck-v0.0.1@sha256:121d302e4d4e4aa9996e1bae6651ce6f852510875e2fc243b2e9ebc818cef012 AS healthcheck


FROM node:26.14-bookworm-slim@sha256:c54438ba7af5c051f986abcbd084d07111a0c442343f3c27941806a4dddcb57c AS node-base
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
ENV SERVICE_PORT=$SERVICE_PORT
COPY --chmod=755 ./scripts/entrypoint.sh /entrypoint.sh
COPY --chmod=755 ./scripts/build.sh /usr/local/bin/build.sh
COPY --chmod=755 ./scripts/dev.sh /usr/local/bin/dev.sh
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
COPY --chmod=644 ./routes.mjs /usr/local/share/routes.mjs
