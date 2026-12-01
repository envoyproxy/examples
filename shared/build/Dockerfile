# The snapshot of the package archives that packages are installed from, as
# `YYYYMMDDTHHMMSSZ`: any time that https://snapshot.ubuntu.com and
# https://snapshot.debian.org have. To update it, set it to a later time.
ARG APT_SNAPSHOT=20261113T000000Z


FROM envoyproxy/envoy-build:ci-v0.2.5@sha256:8fdf16ea0d40cb0e4726b13f97df8b73e80e331b206b62b224ceb2498149a1d5
ENV DEBIAN_FRONTEND=noninteractive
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
    { echo 'Acquire::Retries "5";'; echo 'Acquire::Retries::Delay::Maximum "30";'; echo 'Acquire::http::Timeout "60";'; echo 'Acquire::https::Timeout "60";'; } > /etc/apt/apt.conf.d/80-retries \
    && apt-get update \
    && apt-get install --no-install-recommends -y gosu
