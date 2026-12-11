# charmed-postgresql rock on riscv64: verified result

Source: https://github.com/canonical/charmed-postgresql-rock, branch
16-24.04, commit 4be40a00353df854e00e32c4f8f592ed4870802d (16.15).

Change (0001-riscv64-platform.patch): add `riscv64:` to the platforms.
The rock stages the snap `charmed-postgresql` from 16/edge; the snap
store has a riscv64 build (rev 438, 16.15, 2026-11-12).

Build on titan2vm1: `./build.sh ~/rocks-pg/work`, about 8 minutes,
rockcraft 1.22.1.

Output: charmed-postgresql_16.15_riscv64.rock (290 MB)
sha256 70a6b7d7fc470b12e9aea5c929f6fdcd6b03856558d79a0326837bd50b0671bb

Checked:
* config architecture riscv64, os linux, entrypoint
  `/usr/bin/pebble enter`
* the layers unpacked (3 layers, 784 MB): usr/lib/postgresql/16/bin/postgres
  and all 24 sampled ELF files are RISC-V; patroni is a Python script
* `skopeo copy` into rootless podman storage fails (uid 584788 is not in
  the subuid range); `skopeo copy` to a docker-archive works:

      skopeo copy oci-archive:charmed-postgresql_16.15_riscv64.rock \
        docker-archive:charmed-postgresql.tar:ghcr.io/canonical/charmed-postgresql:16.15-24.04_edge
