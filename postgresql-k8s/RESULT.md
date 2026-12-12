# postgresql-k8s charm on riscv64: verified result

Source: https://github.com/canonical/postgresql-k8s-operator, branch
16/edge, commit 0c6be7f0679f7a150b0e9d8f0cf9c3cbfa13bcaf.

Changes (0001-riscv64-platform.patch, patch-arch.py):
* platforms: add `ubuntu@24.04:riscv64:`
* part poetry-deps: `build-snaps: rustup/latest/stable` and `rustup
  default 1.100.1`. poetry needs cryptography (keyring -> secretstorage)
  and there is no riscv64 wheel. Without it the build stops with
  "Target triple not supported by rustup: riscv64-unknown-linux-gnu".
* metadata.yaml: `assumes` juju >= 4.0.0, < 5 (the Juju 4.1-beta3 on
  riscv64; the upstream charm asks for 3.x).
* patch-arch.py, run by build.sh on the packed charm: the library
  single_kernel_postgresql (utils/arch.py) accepts only amd64 and arm64.
  Without the change the charm is blocked with "Charm version
  incompatible with riscv64 architecture".

Deployment needs the workload image pulled from a registry. With an image
imported from a tar, Kubernetes reports `imageID: sha256:<id>` and the
library charm_refresh fails in `image_id.split("@")` (hook
database-peers-relation-created). Use
`--resource postgresql-image=docker.io/xypron/charmed-postgresql:16.15-24.04_edge-riscv64.1`.

Tested on Juju 4.1-beta3 / Canonical Kubernetes 1.37.1 riscv64: unit
active, PostgreSQL 16.15 on riscv64-unknown-linux-gnu, table create,
insert and select work from psql. The passwords are in the Juju secret
`database-peers.postgresql.app` (no get-password action in charm 16).

Needs: charmcraft 4.5.1 (snap, classic), LXD.
Build on titan2vm1: `./build.sh ~/charm-pg/work`, about 75 minutes (Rust
compile of cryptography, pydantic-core and rpds-py).

Output: postgresql-k8s_ubuntu@24.04-riscv64.charm (41 MB)
sha256 6a92c8126dd9c217bb1392acc776e6495beeb235a635da7764971364f34d03c9
manifest base ubuntu 24.04, architecture riscv64. The native libraries in
the venv (cryptography, pydantic_core, rpds, psycopg2) are RISC-V ELF.
This file, built by build.sh from a clean tree, was deployed (revision 6)
became active, and passed the psql test
(select version(), create table, insert, count). `refresh_versions.toml` says `16/1.252.0+dirty`,
because the build applies the patches to a git tree.
