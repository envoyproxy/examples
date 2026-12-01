# The snapshot of the package archives that packages are installed from, as
# `YYYYMMDDTHHMMSSZ`: any time that https://snapshot.ubuntu.com and
# https://snapshot.debian.org have. To update it, set it to a later time.
ARG APT_SNAPSHOT=20261113T000000Z


FROM debian:bookworm-slim@sha256:b1211f6d19afd012477bd34fdcabb6b663d680e0f4b0537da6e6b0fd057a3ec3 AS websocket-base
# `websocat` is statically linked: it needs nothing to be installed, and is
# added with its checksum, rather than downloaded with a tool that has to be
# installed first.
ADD --checksum=sha256:dc5524b9f03a344b88a12c859fb02f8bb56b3373dbc43a6e0c45a2ab52b853d7 \
    --chmod=755 \
    https://github.com/vi/websocat/releases/download/v1.11.0/websocat.x86_64-unknown-linux-musl \
    /usr/local/bin/websocat
ENTRYPOINT ["websocat"]


FROM websocket-base AS websocket-client
ENV DEBIAN_FRONTEND=noninteractive
ADD interact.sh /interact.sh
RUN chmod +x /interact.sh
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
    apt-get update \
    && apt-get install --no-install-recommends -y expect
ENTRYPOINT ["/interact.sh"]


FROM websocket-base
