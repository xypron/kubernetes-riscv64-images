#!/usr/bin/env python3
"""Add riscv64 to the architecture check of the charm library.

single_kernel_postgresql/utils/arch.py of postgresql-charms-single-kernel
16.3.33 accepts only amd64 and arm64. On other architectures the charm
starts a fallback charm that sets the blocked status "Charm version
incompatible with riscv64 architecture".

Usage: patch-arch.py <path of arch.py>
"""
import sys

path = sys.argv[1]
text = open(path).read()
old = 'if ("amd64" in manifest and hw_arch == "x86_64") or ('
new = (
    'if ("riscv64" in manifest and hw_arch == "riscv64") or '
    '("amd64" in manifest and hw_arch == "x86_64") or ('
)
if new in text:
    sys.exit(0)
if old not in text:
    sys.exit("arch.py has changed, the patch does not apply: " + path)
open(path, "w").write(text.replace(old, new, 1))
