ARG ENVOY_VERSION=dev


# https://github.com/envoyproxy/toolshed/tree/main/rust/healthcheck
FROM envoyproxy/toolshed:healthcheck-v0.0.1@sha256:121d302e4d4e4aa9996e1bae6651ce6f852510875e2fc243b2e9ebc818cef012 AS healthcheck


FROM envoyproxy/envoy:${ENVOY_VERSION} AS envoy


FROM python:3.12.16-slim-bookworm@sha256:935c3c5b12357a7e10caa9c1e6ca5692344d97cf229832ef584be2cec9fc03df AS python-base
ARG PYTHON_REQUIREMENTS_FILE=aiohttp/requirements.txt
ADD "$PYTHON_REQUIREMENTS_FILE" /tmp/requirements.txt


FROM python-base AS python-grpc-client
WORKDIR /client
RUN pip install --retries 5 --timeout 60 --require-hashes -qr /tmp/requirements.txt
# Copy the sources, including the stubs
COPY --chmod=777 client.py /client/grpc-kv-client.py
COPY kv /client/kv
CMD tail -f /dev/null


FROM python-base AS aiohttp-service
ARG SERVICE_PORT=8080
ENV SERVICE_PORT=$SERVICE_PORT
ADD "$PYTHON_REQUIREMENTS_FILE" /tmp/requirements.txt
RUN pip3 install --retries 5 --timeout 60 --require-hashes -qr /tmp/requirements.txt \
    && mkdir /code
COPY --from=healthcheck /healthcheck /usr/local/bin/healthcheck
COPY <<EOF /etc/healthcheck.yaml
checks:
  ready:
    tcp:
      port: ${SERVICE_PORT}
EOF
HEALTHCHECK \
    --interval=2s \
    --timeout=2s \
    --start-period=30s \
    --retries=5 \
    CMD ["/usr/local/bin/healthcheck", "ready"]
ENTRYPOINT ["python3", "/code/service.py"]


FROM aiohttp-service AS aiohttp-tracing-service
ADD tracing/service.py /code/service.py


FROM aiohttp-service AS aiohttp-tracing-service2
ADD tracing/service2.py /code/service.py


FROM aiohttp-service AS aiohttp-tracing-service3
COPY --from=envoy /usr/local/bin/envoy /usr/local/bin/envoy
COPY --chmod=777 tracing/start_service.sh /usr/local/bin/start_service.sh
ADD tracing/service2.py /code/service.py
ENTRYPOINT ["/usr/local/bin/start_service.sh"]


FROM aiohttp-service AS aiohttp-hello-service
ADD service.py /code/service.py


FROM aiohttp-service AS aiohttp-data-service
RUN mkdir -p /code/data
RUN dd if=/dev/zero of="/code/data/file.txt" bs=1024 count=10240 \
    && dd if=/dev/zero of="/code/data/file.json" bs=1024 count=10240
ADD data-service.py /code/service.py


FROM aiohttp-service AS aiohttp-postgres-service
ADD postgres/requirements.txt /tmp/requirements.txt
RUN pip3 install -qr /tmp/requirements.txt
