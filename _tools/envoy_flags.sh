#!/bin/bash -e

# Print the Bazel flags for the version of Envoy that the examples are to be
# run with: `ENVOY_VERSION`, or their default if that is not set.
#
# A pass is only cached for the images that it was run with. The `dev` images
# are replaced often, so they are pulled here, by the Docker that is to run the
# examples, and their ids are given to Bazel. A build uses an image that Docker
# already has, so what is tested is what the cache is for.
#
# The images of a release do not change, and its version is enough.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENVOY_IMAGE="${ENVOY_IMAGE:-envoyproxy/envoy}"
ENVOY_VERSION="${ENVOY_VERSION:-}"
DEFAULT_VERSION="$(sed -n 's/^ARG ENVOY_VERSION=//p' "${ROOT}/_shared/envoy/Dockerfile")"
VARIANTS=("" distroless- contrib- contrib-distroless-)

version="${ENVOY_VERSION:-${DEFAULT_VERSION}}"

if [[ -z "$version" ]]; then
    echo "ERROR: no default ENVOY_VERSION in _shared/envoy/Dockerfile" >&2
    exit 1
fi

if [[ "$version" == dev ]]; then
    ids=()
    for variant in "${VARIANTS[@]}"; do
        tag="${ENVOY_IMAGE}:${variant}${version}"
        docker pull -q "$tag" > /dev/null
        ids+=("$(docker inspect --format='{{.Id}}' "$tag")")
    done
    image_id="$(IFS=,; echo "${ids[*]}")"
else
    image_id="$version"
fi

if [[ -n "$ENVOY_VERSION" ]]; then
    echo "--//:envoy-version=${ENVOY_VERSION}"
fi
echo "--//:envoy-image-id=${image_id}"
