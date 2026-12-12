#!/bin/bash
# Build the postgresql-k8s charm (16/edge) for riscv64 on a riscv64
# host. The charm needs the workload image charmed-postgresql, see
# ../charmed-postgresql/.
# Needs: charmcraft (snap, classic), LXD, the user in the lxd group.
# Usage: ./build.sh [workdir]
set -euo pipefail

WORKDIR="${1:-$HOME/charms}"
REPO=https://github.com/canonical/postgresql-k8s-operator
BRANCH=16/edge
COMMIT=0c6be7f0679f7a150b0e9d8f0cf9c3cbfa13bcaf
HERE="$(cd "$(dirname "$0")" && pwd)"
# Work around the rseq kernel bug (LP: #2191597): no rseq in glibc.
export GLIBC_TUNABLES=glibc.pthread.rseq=0

mkdir -p "$WORKDIR"
cd "$WORKDIR"
[ -d postgresql-k8s-operator ] || git clone -b "$BRANCH" "$REPO"
cd postgresql-k8s-operator
git fetch -q origin "$COMMIT" 2>/dev/null || git fetch -q origin
git reset -q --hard
git checkout -q -B riscv64 "$COMMIT"
git apply "$HERE/0001-riscv64-platform.patch"

# charmcraft needs a terminal
script -qfec 'charmcraft pack --verbosity=verbose' \
  "$WORKDIR/charm-postgresql-k8s.out"

# The library of the charm accepts only amd64 and arm64 in its
# architecture check (see patch-arch.py): patch it in the packed charm.
CHARM=$(ls postgresql-k8s_*.charm)
FIX="$WORKDIR/fix"
rm -rf "$FIX"
mkdir "$FIX"
unzip -q "$CHARM" -d "$FIX"
python3 "$HERE/patch-arch.py" \
  "$FIX/venv/lib/python3.12/site-packages/single_kernel_postgresql/utils/arch.py"
rm -f "$CHARM"
(cd "$FIX" && zip -q -r -X "$OLDPWD/$CHARM" .)
rm -rf "$FIX"
ls -l postgresql-k8s_*.charm
