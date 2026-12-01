ARG ENVOY_VERSION=dev
# The snapshot of the package archives that packages are installed from, as
# `YYYYMMDDTHHMMSSZ`: any time that https://snapshot.ubuntu.com and
# https://snapshot.debian.org have. To update it, set it to a later time.
ARG APT_SNAPSHOT=20261113T000000Z


FROM envoyproxy/envoy:${ENVOY_VERSION} AS envoy


FROM python:3.12.16-slim-bookworm@sha256:935c3c5b12357a7e10caa9c1e6ca5692344d97cf229832ef584be2cec9fc03df AS python-base
RUN rm -f /etc/apt/apt.conf.d/docker-clean \
    && echo 'Binary::apt::APT::Keep-Downloaded-Packages "true";' | tee /etc/apt/apt.conf.d/keep-cache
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
ENV DEBIAN_FRONTEND=noninteractive \
    SERVICE_PORT=$SERVICE_PORT
ADD "$PYTHON_REQUIREMENTS_FILE" /tmp/requirements.txt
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
    pip3 install --retries 5 --timeout 60 --require-hashes -qr /tmp/requirements.txt \
    && apt-get update \
    && apt-get install -y --no-install-recommends netcat-traditional \
    && mkdir /code
HEALTHCHECK \
    --interval=2s \
    --timeout=2s \
    --start-period=30s \
    --retries=5 \
    CMD nc -zv localhost "$SERVICE_PORT"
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


FROM aiohttp-tracing-service3 AS aiohttp-jaeger-service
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
    apt-get update \
    && apt-get install --no-install-recommends -y curl
#
# for discussion on jaeger binary compatibility, and the source of the file, see here:
#  https://github.com/envoyproxy/envoy/issues/11382#issuecomment-638012072
#
RUN echo "4a7d17d4724ee890490bcd6cfdedb12a02316a3d33214348d30979abd201f1ca  /usr/local/lib/libjaegertracing_plugin.so" > /tmp/checksum \
         && curl --fail --retry 5 --retry-all-errors --retry-delay 2 -Lso /tmp/jaeger.tar.gz https://github.com/envoyproxy/misc/releases/download/jaegertracing-plugin/jaegertracing-plugin-centos.tar.gz \
         && tar zxf /tmp/jaeger.tar.gz -C /usr/local/lib \
         && rm /tmp/jaeger.tar.gz \
         && mv /usr/local/lib/libjaegertracing.so.0.4.2 /usr/local/lib/libjaegertracing_plugin.so \
         && sha256sum -c /tmp/checksum \
         && rm /tmp/checksum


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
