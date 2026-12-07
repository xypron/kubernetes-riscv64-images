#!/usr/bin/env python3
"""Scan the published riscv64 images for ELF files that depend on host or
OpenSSL libraries.

Usage: scan-elf.py WORKDIR [HUBUSER] [IMAGE...]

For every image of images.tsv the image is pulled by digest (published.tsv)
with skopeo, unpacked below WORKDIR and every ELF file is inspected with
readelf. The report lists the ELF files that
  * are linked to libssl or libcrypto (NEEDED), or
  * contain the string libcrypto.so, i.e. dlopen the library (Go OpenSSL
    backend), or
  * were built with GOEXPERIMENT=opensslcrypto.
Static executables have no interpreter and need nothing from the host.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))


def read_tsv(name):
    rows = []
    with open(os.path.join(HERE, name)) as f:
        for line in f:
            if line.startswith('#') or not line.strip():
                continue
            rows.append(line.rstrip('\n').split('\t'))
    return rows


def sh(cmd, **kw):
    return subprocess.run(cmd, check=True, **kw)


def rmtree(path):
    if os.path.isdir(path) and not os.path.islink(path):
        shutil.rmtree(path)
    elif os.path.lexists(path):
        os.unlink(path)


def unpack(blobdir, root):
    with open(os.path.join(blobdir, 'manifest.json')) as f:
        manifest = json.load(f)
    for layer in manifest['layers']:
        digest = layer['digest'].split(':')[1]
        with tarfile.open(os.path.join(blobdir, digest), 'r:*') as t:
            for m in t:
                base = os.path.basename(m.name)
                parent = os.path.join(root, os.path.dirname(m.name))
                if base == '.wh..wh..opq':
                    if os.path.isdir(parent):
                        for e in os.listdir(parent):
                            rmtree(os.path.join(parent, e))
                    continue
                if base.startswith('.wh.'):
                    rmtree(os.path.join(parent, base[4:]))
                    continue
                if m.isdev() or m.isfifo():
                    continue
                try:
                    t.extract(m, root, filter='data')
                except Exception:
                    # e.g. absolute symlinks are refused by the data filter
                    pass


def elfinfo(path):
    with open(path, 'rb') as f:
        if f.read(4) != b'\x7fELF':
            return None
    lout = subprocess.run(['readelf', '-lW', path], capture_output=True,
                          text=True).stdout
    dout = subprocess.run(['readelf', '-dW', path], capture_output=True,
                          text=True).stdout
    m = re.search(r'Requesting program interpreter: ([^\]]+)\]', lout)
    interp = m.group(1) if m else ''
    needed = re.findall(r'\(NEEDED\)\s+Shared library: \[([^\]]+)\]', dout)
    rpath = re.findall(r'\((?:RPATH|RUNPATH)\)\s+Library \w+: \[([^\]]*)\]',
                       dout)
    with open(path, 'rb') as f:
        data = f.read()
    return {
        'interp': interp,
        'needed': needed,
        'rpath': ':'.join(rpath),
        'dlopen': b'libcrypto.so' in data or b'libssl.so' in data,
        'ossl': b'opensslcrypto' in data,
        'go': b'Go buildinf:' in data,
    }


def scan(root):
    total = 0
    static = 0
    findings = []
    libs = []
    for dirpath, _dirs, files in os.walk(root):
        for name in files:
            path = os.path.join(dirpath, name)
            rel = '/' + os.path.relpath(path, root)
            if os.path.islink(path) or not os.path.isfile(path):
                continue
            if name.startswith(('libcrypto.so', 'libssl.so')):
                libs.append(rel)
            if os.path.getsize(path) < 64:
                continue
            info = elfinfo(path)
            if info is None:
                continue
            total += 1
            if not info['interp'] and not info['needed']:
                static += 1
            ssl_needed = [n for n in info['needed']
                          if n.startswith(('libssl', 'libcrypto'))]
            if ssl_needed or info['dlopen'] or info['ossl']:
                info['path'] = rel
                info['ssl_needed'] = ssl_needed
                findings.append(info)
    return total, static, findings, libs


def main():
    workdir = os.path.abspath(sys.argv[1])
    hubuser = sys.argv[2] if len(sys.argv) > 2 else 'xypron'
    only = sys.argv[3:]
    os.makedirs(workdir, exist_ok=True)
    os.environ['TMPDIR'] = workdir
    published = {}
    for row in read_tsv('published.tsv'):
        published[row[1]] = row[2]
    out = []
    for name, tar, ref, tag in read_tsv('images.tsv'):
        if only and name not in only:
            continue
        hub = 'docker.io/%s/%s:%s' % (hubuser, name, tag)
        digest = published.get(hub)
        src = 'docker://' + (hub.split(':')[0] + '@' + digest if digest
                             else hub)
        blobs = os.path.join(workdir, name + '.blobs')
        root = os.path.join(workdir, name + '.root')
        rmtree(blobs)
        rmtree(root)
        print('== %s  %s' % (name, src), flush=True)
        sh(['skopeo', 'copy', src, 'dir:' + blobs],
           stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
        os.makedirs(root)
        unpack(blobs, root)
        total, static, findings, libs = scan(root)
        print('   ELF files: %d, static: %d, libcrypto/libssl files in '
              'image: %s' % (total, static, libs or 'none'), flush=True)
        for fi in sorted(findings, key=lambda x: x['path']):
            print('   %-45s interp=%s rpath=%s needed=%s dlopen=%s '
                  'opensslcrypto=%s go=%s' % (
                      fi['path'], fi['interp'] or '-', fi['rpath'] or '-',
                      ','.join(fi['ssl_needed']) or '-', fi['dlopen'],
                      fi['ossl'], fi['go']), flush=True)
        out.append((name, total, static, len(findings), libs))
        rmtree(blobs)
        rmtree(root)
    print('\nSUMMARY')
    for name, total, static, n, libs in out:
        print('%-28s elf=%-5d static=%-4d ssl-related=%-4d libcrypto in '
              'image=%s' % (name, total, static, n, 'yes' if libs else 'no'))
    print('SCAN-DONE')


if __name__ == '__main__':
    main()
