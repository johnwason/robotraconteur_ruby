#!/usr/bin/env bash
# Build/run helper. All builds run in podman.
#   scripts/podman.sh image          build the dev image
#   scripts/podman.sh build [all|ruby]  build the upstream core and the Ruby extension
#   scripts/podman.sh test [files..] run tests (no network)
#   scripts/podman.sh regen          regenerate the committed SWIG sources
#   scripts/podman.sh shell [cmd..]  shell in the container (no network)
# Upstream robotraconteur/ is mounted read-only (RR_SRC_DIR overrides its location).
# The ccache lives in the rr-ruby-cache volume, or in $RRRB_CACHE_DIR when set (CI).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
RR_SRC_DIR="${RR_SRC_DIR:-$ROOT/robotraconteur}"
IMAGE="${RRRB_IMAGE:-localhost/rr-ruby-dev:latest}"

image() {
  podman build -t "$IMAGE" -f "$HERE/docker/Dockerfile.dev" "$HERE/docker"
}

run() {
  local net="$1"; shift
  podman image exists "$IMAGE" || image
  local cache_mount
  if [ -n "${RRRB_CACHE_DIR:-}" ]; then
    mkdir -p "$RRRB_CACHE_DIR"
    cache_mount="$RRRB_CACHE_DIR:/cache:Z"
  else
    podman volume exists rr-ruby-cache || podman volume create rr-ruby-cache >/dev/null
    cache_mount="rr-ruby-cache:/cache"
  fi
  podman run --rm -i $( [ -t 0 ] && echo -t ) \
    --network="$net" \
    --userns=keep-id ${RRRB_PODMAN_ARGS:-} \
    -e HOME=/tmp/home \
    $(for v in JOBS BUILD_TYPE RR_TESTING TESTOPTS; do [ -n "${!v:-}" ] && echo "-e $v=${!v}"; done) \
    -v "$RR_SRC_DIR:/work/robotraconteur:ro,Z" \
    -v "$HERE:/work/robotraconteur_ruby:Z" \
    -v "$cache_mount" \
    "$IMAGE" bash -c 'mkdir -p $HOME /cache/ccache; '"$*"
}

cmd="${1:-build}"; shift || true
case "$cmd" in
  image) image ;;
  build) run none "scripts/build.sh $*" ;;
  test)  run none "scripts/test.sh $*" ;;
  regen) run none "scripts/regen_swig.sh $*" ;;
  shell) run none "${*:-bash}" ;;
  *) echo "unknown command $cmd" >&2; exit 2 ;;
esac
