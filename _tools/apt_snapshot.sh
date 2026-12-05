#!/bin/bash -e

# Set the snapshot of the package archives that the images of the examples
# install packages from: `ARG APT_SNAPSHOT=...` in each Dockerfile that has it.
#
#   _tools/apt_snapshot.sh [SNAPSHOT]
#
# SNAPSHOT is a time, as `YYYYMMDDTHHMMSSZ`, and is the start of today (UTC) if
# it is not given. Nothing is changed unless both snapshot services have it.

set -o pipefail

SNAPSHOT="${1:-$(date -u +%Y%m%dT000000Z)}"

# A file that each archive has, to ask the snapshot services for.
UBUNTU_URL="https://snapshot.ubuntu.com/ubuntu/${SNAPSHOT}/dists/noble/InRelease"
DEBIAN_URL="https://snapshot.debian.org/archive/debian/${SNAPSHOT}/dists/bookworm/InRelease"

if [[ ! "$SNAPSHOT" =~ ^[0-9]{8}T[0-9]{6}Z$ ]]; then
    echo "Snapshot must be a time, as YYYYMMDDTHHMMSSZ: ${SNAPSHOT}" >&2
    exit 1
fi

# The services answer for a time that is yet to come (Debian with the last
# snapshot that it has), which is not a snapshot to pin.
if [[ "$SNAPSHOT" > "$(date -u +%Y%m%dT%H%M%SZ)" ]]; then
    echo "Snapshot is in the future: ${SNAPSHOT}" >&2
    exit 1
fi

for url in "$UBUNTU_URL" "$DEBIAN_URL"; do
    if ! curl --fail --silent --show-error --location --retry 5 --retry-all-errors --output /dev/null "$url"; then
        echo "Snapshot is not available: ${url}" >&2
        exit 1
    fi
done

mapfile -t dockerfiles < <(git grep -l '^ARG APT_SNAPSHOT=' -- '*Dockerfile*')
if [[ "${#dockerfiles[@]}" -eq 0 ]]; then
    echo "No Dockerfile sets APT_SNAPSHOT" >&2
    exit 1
fi

sed -i -E "s/^(ARG APT_SNAPSHOT=).*/\\1${SNAPSHOT}/" "${dockerfiles[@]}"

echo "APT_SNAPSHOT=${SNAPSHOT}:"
printf '  %s\n' "${dockerfiles[@]}"
