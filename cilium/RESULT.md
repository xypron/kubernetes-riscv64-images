# cilium agent rock on riscv64: verified result

Source: https://github.com/canonical/cilium-rocks
Commit: 15659e5e1dbcc05b0939f7bd0894350ca51db82f (recipe 1.20.0)

Changes (0001-riscv64-build.patch), a riscv64-only variant of the recipe:
* platforms: riscv64 only; base and build-base ubuntu@24.04. The jammy
  suites do not carry clang-19/llvm-19 for riscv64 and apt.llvm.org has
  no riscv64 (Architectures: amd64 i386 s390x arm64). noble-updates has
  clang-19 and llvm-19 for riscv64.
* package-repositories removed (all were jammy or apt.llvm.org).
* bazelisk and cilium-envoy parts removed: no Bazel for riscv64 yet
  (PLAN.md 3.2). Envoy is disabled in the snap by default.
* zig part removed: the Go build uses the native gcc instead of
  `zig cc -target ...2.31`. This also removes a download at build time.
* llvm part: stage clang-19 and llvm-19 from the archive and link
  clang, llc, llvm-objcopy, llvm-strip into /usr/local/bin, instead of
  building LLVM 19 from source.
* openssl part: no openssl-fips-module-3 (Ubuntu Pro, no riscv64).

This is not mergeable as is: it drops amd64/arm64. A merge request has
to make the changes per architecture.

Build on titan2vm1: about 65 minutes.

Output: cilium_1.20.0_riscv64.rock (370200064 bytes)
sha256 744aa0218f019d57e32ea312d90a2af90aaafbbba398f41bc37e6934fbf1f812

Checked with skopeo: architecture riscv64, os linux, 4 layers.
Not yet checked: BPF programs compile with clang-19 in the image, the
agent starts, connectivity.

Import reference: ghcr.io/canonical/cilium:1.20.0-ck0

## Run on titan2vm1 (kernel 7.0.0-42)

With 0001 only, the agent started but the verifier rejected the datapath
(`misaligned packet access`). 0002-riscv64-bpf-any-alignment.patch adds
BPF_F_ANY_ALIGNMENT on riscv64. With it the agent is Running 1/1, so
clang-19 compiles the BPF programs and the kernel loads them, and CoreDNS
starts. See PLAN.md 7.7.

rock sha256 313fdf088ca6df5f24ce9946a23124a1255dd1af177816a5a1176e5aa816d58a

## Current image: 1.20.0-ck0-riscv64.3

The notes above are the history of the first build. Since then:
* Envoy is built inside the rock (0003, bazel-*.patch, riscv64.bazelrc).
  Bazel is built from source first, the build takes about 6 hours.
* 0004: cilium-mount, cilium-sysctlfix, cilium-cni and loopback run on
  the host. They are built with CGO_ENABLED=0 GOEXPERIMENT=nosystemcrypto,
  so they need no libcrypto of the host.
* 0005, 0006: the upstream change 67c619cb0a43 (cilium/cilium#48016)
  removes the agent probe for bpf_set_retval. Linux 7.2 and later reject
  it with `R1 is not a scalar`.

Checked on Ubuntu 26.04, riscv64: the agent and the operator are Running
1/1 without restarts on Linux 7.0.0-43 (titan2vm1) and on Linux 7.3.0-10
(k3). The restarted agent on 7.0 restored 7 endpoints.
Not checked: traffic through the datapath after a fresh start on 7.0, and
the gateway and load balancer on 7.3.

rock sha256 e6848b9b5eb8b1f7c123bac51354dc1e98a37e7b44e7d2ed63ca2aed076837b4
tar sha256 61d45468a3fe7c13ad58c9f0b9383ca777c09037d8b88a880225a018bdfb0cf9
image ID sha256:f39a53adb165bcc34f3769031c770de7649f22725d19596650b32a399e2f08eb
Docker Hub xypron/cilium:1.20.0-ck0-riscv64.3
sha256:bb2146e0d20e79a28460f9d3a2b56b829bc13d82226128144ff98fb49bfbbffc
