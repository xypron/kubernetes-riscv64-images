#!/bin/bash
# Build the Juju operator images for riscv64 on a riscv64 host:
#   jujud-operator:4.1-beta3 (agents jujuagentd, jujuc, containeragent,
#   pebble) and charm-base:ubuntu-24.04.
# Needs: git, go (snap), musl-tools, musl-dev, podman, build tools for
#   dqlite (autoconf, automake, libtool, pkg-config, wget).
# Usage: ./build.sh [workdir]
# Names: the pod of the controller asks for ghcr.io/juju/<image>. The
#   snap of juju 4.1-beta3 names the first pod after
#   us-central1-docker.pkg.dev/gothic-list-89514/juju-testing/juju, see
#   RESULT.md.
set -euo pipefail

WORKDIR="${1:-$HOME/juju-build}"
JUJU_COMMIT=00c15e16bad4144382d16b3c5bfdd826eceeacc5
CHARM_BASE_COMMIT=adfbcf0841cb6a7aa5f15f1b7c9ad39929453f65
HERE="$(cd "$(dirname "$0")" && pwd)"
# Work around the rseq kernel bug (LP: #2191597): no rseq in glibc.
export GLIBC_TUNABLES=glibc.pthread.rseq=0
export PATH=/snap/bin:$PATH

mkdir -p "$WORKDIR"
cd "$WORKDIR"
[ -d juju ] || git clone https://github.com/juju/juju.git
git -C juju fetch -q origin "$JUJU_COMMIT" 2>/dev/null || git -C juju fetch -q origin
git -C juju checkout -q "$JUJU_COMMIT"
[ -d charm-base-images ] ||
  git clone https://github.com/juju/charm-base-images.git
git -C charm-base-images fetch -q origin "$CHARM_BASE_COMMIT" 2>/dev/null ||
  git -C charm-base-images fetch -q origin
git -C charm-base-images checkout -q "$CHARM_BASE_COMMIT"

# Static dqlite libraries with the Ubuntu musl-gcc, no sudo.
J="$WORKDIR/juju" W="$WORKDIR/dqlite-build" "$HERE/build-dqlite.sh"

# The agents. The make rule links /usr/bin/musl-gcc into _deps.
# A segfault in the toolchain (rseq bug) needs a rerun.
for try in $(seq 1 10); do
  (cd juju && make go-agent-build) && break
  echo "make failed (try $try), rerun" >&2
  [ "$try" -lt 10 ] || exit 1
done

# jujud-operator: the Dockerfile of juju copies ${TARGETOS}_${TARGETARCH}/bin.
STAGE="$WORKDIR/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE/linux_riscv64/bin"
cp juju/caas/Dockerfile "$STAGE/"
for b in jujuagentd jujuc containeragent pebble; do
  cp "juju/_build/linux_riscv64/bin/$b" "$STAGE/linux_riscv64/bin/"
done
podman build --platform linux/riscv64 \
  -t ghcr.io/juju/jujud-operator:4.1-beta3 "$STAGE"

# charm-base
podman build --platform linux/riscv64 \
  --build-arg BASE_IMAGE=public.ecr.aws/ubuntu/ubuntu:24.04 \
  -f charm-base-images/Dockerfile-ubuntu-noble \
  -t ghcr.io/juju/charm-base:ubuntu-24.04 charm-base-images/ubuntu-context

# One image per tar (podman save with several images writes one image
# with all the tags).
for i in jujud-operator:4.1-beta3 charm-base:ubuntu-24.04; do
  podman save --format docker-archive -o "${i%%:*}.tar" "ghcr.io/juju/$i"
done
ls -l jujud-operator.tar charm-base.tar
