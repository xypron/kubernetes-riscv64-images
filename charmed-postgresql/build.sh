#!/bin/bash
# Build the charmed-postgresql rock for riscv64 on a riscv64 host.
# The rock stages the snap charmed-postgresql (track 16/edge), which
# has a riscv64 build in the snap store.
# Usage: ./build.sh [workdir]
set -euo pipefail

WORKDIR="${1:-$HOME/rocks}"
REPO=https://github.com/canonical/charmed-postgresql-rock
BRANCH=16-24.04
COMMIT=4be40a00353df854e00e32c4f8f592ed4870802d
HERE="$(cd "$(dirname "$0")" && pwd)"
# Work around the rseq kernel bug (LP: #2191597): no rseq in glibc.
export GLIBC_TUNABLES=glibc.pthread.rseq=0

mkdir -p "$WORKDIR"
cd "$WORKDIR"
[ -d charmed-postgresql-rock ] || git clone -b "$BRANCH" "$REPO"
cd charmed-postgresql-rock
git fetch -q origin "$COMMIT" 2>/dev/null || git fetch -q origin
git reset -q --hard
git checkout -q -B riscv64 "$COMMIT"
git apply "$HERE/0001-riscv64-platform.patch"

# rockcraft needs a terminal
script -qfec 'rockcraft pack --verbosity=verbose' "$WORKDIR/rock-charmed-postgresql.out"
ls -l charmed-postgresql_*_riscv64.rock
