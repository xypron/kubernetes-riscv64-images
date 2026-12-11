# postgresql-k8s charm on riscv64: verified result

Source: https://github.com/canonical/postgresql-k8s-operator, branch
16/edge, commit 0c6be7f0679f7a150b0e9d8f0cf9c3cbfa13bcaf.

Changes (0001-riscv64-platform.patch):
* platforms: add `ubuntu@24.04:riscv64:`
* part poetry-deps: `build-snaps: rustup/latest/stable` and `rustup
  default 1.100.1`. poetry needs cryptography (keyring -> secretstorage)
  and there is no riscv64 wheel. Without it the build stops with
  "Target triple not supported by rustup: riscv64-unknown-linux-gnu".

Needs: charmcraft 4.5.1 (snap, classic), LXD.
Build on titan2vm1: `./build.sh ~/charm-pg/work`, about 75 minutes (Rust
compile of cryptography, pydantic-core and rpds-py).

Output: postgresql-k8s_ubuntu@24.04-riscv64.charm (41 MB)
sha256 14299ce1726c585ef27857552efb4ae4d935814fc8485eca3d17de7a1c42a530
manifest base ubuntu 24.04, architecture riscv64. The native libraries in
the venv (cryptography, pydantic_core, rpds, psycopg2) are RISC-V ELF.
