# Juju 4.1-beta3 operator images on riscv64: verified result

Sources (pinned in build.sh):
* https://github.com/juju/juju, commit 00c15e16bad4144382d16b3c5bfdd826eceeacc5
  (branch 4.1, v4.1-beta3-11), no patch
* https://github.com/juju/charm-base-images, commit
  adfbcf0841cb6a7aa5f15f1b7c9ad39929453f65, no patch

Build on titan2vm1 (Ubuntu 26.04, riscv64, Go 1.27 snap, musl-tools and
musl-dev from the archive, podman 5.7): `./build.sh ~/juju-build`.
Complete run from an empty directory: about 20 minutes (run 2 of the
recipe; run 1 found a missing `mkdir -p` in build-dqlite.sh). The
`jujuagentd` agent needs static dqlite libraries, built by
build-dqlite.sh with /usr/bin/musl-gcc and without sudo (the musl-cross-make
GCC 9.4 of the Juju scripts fails with binutils 2.44).

Output (one image per tar):
* jujud-operator.tar: ghcr.io/juju/jujud-operator:4.1-beta3,
  sha256 c7a907af81963c8594cdc1d90f30bf5bf84ec7bcb5d34d3e04f0423fee12be39
* charm-base.tar: ghcr.io/juju/charm-base:ubuntu-24.04,
  sha256 0aa4938748ced8c753dc7d012785184bf2afd602fbd7af63c881c4a0546f5721

Both: architecture riscv64, os linux, entrypoint `sh -c`.

## Use

* Bootstrap with `--bootstrap-constraints arch=riscv64 --constraints
  arch=riscv64`, else the pod gets no node selector for riscv64.
* The juju client of the snap (4.1-beta3) names the images of the first
  pod `us-central1-docker.pkg.dev/gothic-list-89514/juju-testing/juju/...`,
  the controller agent names all later ones `ghcr.io/juju/...`.
  Import the tars under the `ghcr.io/juju` names; for the bootstrap pod
  also under the us-central1 names (skopeo copy to a docker-archive with
  that reference).
* Import with the pod scaled to 0 (`kubectl -n controller-<name> scale
  statefulset controller --replicas=0`). kubelet retries a failed pull
  once a minute or so; a pull of the `ghcr.io` name replaces the imported
  tag by the registry index, which has no riscv64 entry.
* Do not put two images in one tar: `podman save` of two images in
  docker-archive format writes one image with both tags.
* Bootstrap, status and the juju-controller charm (4.1/stable rev 485,
  has riscv64) were tested: controller/0 active/idle.
