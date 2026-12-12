# Canonical Kubernetes, Juju and PostgreSQL on riscv64

The Snap Store has no riscv64 build of Canonical Kubernetes, and the
container images that the snap deploys (CoreDNS, Cilium, the CSI sidecars
and others) have no riscv64 variant either. The same is true for Juju and
for the `postgresql-k8s` charm. This repository holds the exact, repeatable
recipes for these images and for the charm: a patch for the upstream
repository, a build script and a record of the verified result in each
directory. Ready-made images are on Docker Hub (user `xypron`), with their
digests in `published.tsv`. The snap is built from the fork
[xypron/k8s-snap](https://github.com/xypron/k8s-snap), see the
[release](https://github.com/xypron/k8s-snap/releases/tag/v1.37.1-riscv64.1).

Everything is an unofficial build without support from Canonical. It is not
a FIPS build.

This document has four chapters:

1. Kubernetes installation (Canonical Kubernetes, the `k8s` snap)
2. Juju installation
3. PostgreSQL installation and testing
4. Building all the binaries (snap, images, Juju, rock, charm)

## 1. Kubernetes installation

1. Download the snap and its checksum from the
   [release](https://github.com/xypron/k8s-snap/releases/tag/v1.37.1-riscv64.1),
   verify and install it:

   ```bash
   sha256sum -c k8s_v1.37.1_riscv64.snap.sha256
   gpg --verify k8s_v1.37.1_riscv64.snap.asc k8s_v1.37.1_riscv64.snap
   sudo snap install --dangerous --classic k8s_v1.37.1_riscv64.snap
   ```

2. Bootstrap the node with all cluster features switched off. Kubernetes
   starts every pod with a small "pause" container. The pause image that the
   snap uses (`ghcr.io/canonical/k8s-snap/pause:3.10`) has no riscv64
   version, so the setting `sandbox_image` in the file below names a riscv64
   pause image on Docker Hub instead. The features stay off until step 4,
   because their images must be in containerd first. Otherwise kubelet
   downloads an image that does not run on riscv64.

   Copy the whole block into a shell. It writes `bootstrap.yaml` and
   bootstraps the node:

   ```bash
   cat > bootstrap.yaml <<'EOF'
   cluster-config:
     network:
       enabled: false
     dns:
       enabled: false
     gateway:
       enabled: false
     metrics-server:
       enabled: false
   extra-node-containerd-config:
     plugins:
       io.containerd.grpc.v1.cri:
         sandbox_image: docker.io/xypron/pause:3.10
   EOF
   sudo k8s bootstrap --file bootstrap.yaml
   sudo k8s status
   ```

3. Import the riscv64 images into the containerd of the snap. The images
   are on Docker Hub (user `xypron`). The script `fetch.sh` of the
   [kubernetes-riscv64-images](https://github.com/xypron/kubernetes-riscv64-images)
   repository downloads them and imports them under the names that the snap
   asks for (`k8s list-images` prints these names). It pins the digests in
   `published.tsv`, so you always get the same images; only `pause` is
   fetched by its tag. It needs `git`, `skopeo` and `sudo`, and
   the containerd of the snap must be running, which is the case after the
   bootstrap in step 2:

   ```bash
   sudo apt install git skopeo
   git clone https://github.com/xypron/kubernetes-riscv64-images.git
   cd kubernetes-riscv64-images
   DRY=1 ./fetch.sh         # optional: only check that the images exist
   ./fetch.sh               # import all images
   sudo /snap/k8s/current/bin/ctr --address /run/containerd/containerd.sock \
     -n k8s.io images ls -q | grep ghcr.io/canonical
   ```

   To import only some images, name them (the first column of the table):

   ```bash
   ./fetch.sh pause coredns cilium cilium-operator-generic
   ```

   Which images you need depends on the features that you enable in step 4:

   | Feature | Images (Docker Hub `xypron/<name>`) |
   |---|---|
   | always (sandbox of every pod) | `pause` |
   | `network` (Cilium) | `cilium`, `cilium-operator-generic` |
   | `gateway` (Envoy is part of `cilium`) | `cilium` |
   | `dns` | `coredns` |
   | `metrics-server` | `metrics-server` |
   | `local-storage` | `rawfile-localpv`, `csi-node-driver-registrar`, `csi-provisioner`, `csi-resizer`, `csi-snapshotter` |
   | `load-balancer` | `metallb-controller`, `metallb-speaker`; `frr` and `frr-k8s` only for the BGP mode |

   The minimum for a working node with DNS is `pause`, `cilium`,
   `cilium-operator-generic` and `coredns`. The `cilium` image contains
   Envoy, which serves gateway and ingress.

   The `cilium` image was tested on Ubuntu 26.04 with the Linux kernels
   7.0 and 7.3. It includes the upstream change that removes the probe for
   `bpf_set_retval` (cilium/cilium#48016). Without it the agent exits on
   Linux 7.2 and later with `failed to probe helper`. The programs that
   the image copies to the host (`cilium-cni`, `loopback`, `cilium-mount`,
   `cilium-sysctlfix`) are statically linked. They need no OpenSSL library
   on the host, so they also run on hosts that have only OpenSSL 4.

   The images are unofficial rebuilds that are not made or supported by
   Canonical. To import one image by hand, for example from a tar that you
   built yourself with the recipes of the repository:

   ```bash
   sudo /snap/k8s/current/bin/ctr --address /run/containerd/containerd.sock \
     -n k8s.io images import <image>.tar
   ```

   The image inside the tar must carry the name that the snap asks for, for
   example `ghcr.io/canonical/coredns:1.14.7-ck0`.

4. Enable the features. Network and DNS must be switched on in one command
   with kube-proxy off:

   ```bash
   sudo k8s set network.enabled=true network.kube-proxy-enabled=false dns.enabled=true
   sudo k8s status --wait-ready
   sudo k8s kubectl get pods -A
   ```

   `k8s status` shows `dns: enabled at 10.152.183.219`. This is not the
   address of a host. It is the cluster IP of the service `coredns` in the
   namespace `kube-system`, taken from the service range of the cluster
   (10.152.183.0/24, the API server is 10.152.183.1). No network interface
   has this address. Cilium forwards it to the CoreDNS pods, which have
   addresses of the pod range (10.1.0.0/16). Pods use it as their
   nameserver. Look at it with
   `sudo k8s kubectl -n kube-system get svc,pods -o wide`.

   Further features, for example `metrics-server.enabled=true`, are enabled
   the same way. See below for `local-storage`, `load-balancer`, `gateway`
   and `ingress`.

Each node needs the images, so run steps 1 and 3 on every node. A node that
joins the cluster needs the same `extra-node-containerd-config` in its join
file.

### Local storage

Many containers need persistent volumes. The `local-storage` feature
(rawfile-localpv) keeps the volumes in a directory of the node, by default
`/var/snap/k8s/common/rawfile-storage` on the root file system. No special
device or mount is needed, only free space in that file system. Enable the
feature:

```bash
sudo k8s set local-storage.enabled=true
sudo k8s status --wait-ready
sudo k8s kubectl get storageclass
```

Volumes can use all free space of the file system, and they exist only on
this node. To keep the volumes in another directory, for example on a bigger
disk that is already mounted, set the path while the feature is disabled:

```bash
sudo k8s set local-storage.local-path=/data/k8s
```

or set `cluster-config.local-storage.local-path` in `bootstrap.yaml`. To
change the path of an installation that has the feature enabled, run
`sudo k8s disable local-storage` first.

### Load balancer, gateway and ingress

A gateway or an ingress gets an external address from the load balancer.
Enable the load balancer first and give it a free address range of your
network (the range below is an example):

```bash
sudo k8s set load-balancer.enabled=true load-balancer.l2-mode=true \
  load-balancer.cidrs=192.168.103.240/29
sudo k8s enable gateway
sudo k8s enable ingress
sudo k8s kubectl get gatewayclass,ingressclass
```

The classes are `ck-gateway` and `cilium`. The Envoy proxy that serves both
runs inside the `cilium` pods, so no further image is needed. The services
`cilium-gateway-<name>` (gateway) and `cilium-ingress` (ingress) in
`kube-system` show the addresses that they got. A gateway needs a `Gateway`
and an `HTTPRoute`, an ingress needs an `Ingress` with
`ingressClassName: cilium`.

## 2. Juju installation

Juju 4.1 (beta) controls the cluster of chapter 1 as a Kubernetes cloud.
Charmhub has no riscv64 builds of Juju's operator images, so use the images
on Docker Hub (user `xypron`). Their digests are in `published.tsv` of the
[kubernetes-riscv64-images](https://github.com/xypron/kubernetes-riscv64-images)
repository, which you cloned in step 3 of chapter 1. The commands below
run in that clone.

1. Install the client. The `juju` snap has riscv64 builds only in the
   channel `4.1/edge`. It is strictly confined: it cannot read files
   outside your home directory, and it cannot run as root, because the
   client data is in the home directory of the user. Run all `juju`
   commands as the normal user.

   ```bash
   sudo snap install juju --channel=4.1/edge
   ```

2. Import the Juju images into the containerd of the snap, as a user with
   `sudo`. Do this **before** the bootstrap. A pod that is already in
   `ImagePullBackOff` pulls the multi-architecture index, which has no
   riscv64 entry. The script imports each image under the two names that
   Juju asks for (`ghcr.io/juju/...` and the registry of the snap client):

   ```bash
   juju/import.sh
   ```

3. Write the kubeconfig into your home directory, add the cluster as a
   cloud and bootstrap. The constraints are needed, because Juju otherwise
   selects `amd64` nodes. The first bootstrap needs the network feature
   and DNS of chapter 1, and local storage if you deploy charms with
   volumes:

   ```bash
   mkdir -p ~/juju
   sudo k8s config > ~/juju/kubeconfig
   export KUBECONFIG=~/juju/kubeconfig
   juju add-k8s --client k8s-riscv
   juju bootstrap k8s-riscv riscv-ctrl \
     --bootstrap-constraints arch=riscv64 --constraints arch=riscv64
   juju status --model controller
   ```

   The kubeconfig has cluster-admin rights. Keep it private. Set
   `KUBECONFIG` again in every new shell.

The controller charm `juju-controller` is downloaded from Charmhub, which
has riscv64 builds of it.

## 3. PostgreSQL installation and testing

The charm `postgresql-k8s` and its workload image `charmed-postgresql` have
no riscv64 build on Charmhub. The rock is on Docker Hub, and the charm is
in a release of the
[kubernetes-riscv64-images](https://github.com/xypron/kubernetes-riscv64-images)
repository.

1. Install the PostgreSQL client for the test. The package
   `postgresql-client-common` is not enough, it has only the wrapper:

   ```bash
   sudo apt install postgresql-client
   ```

2. Get the charm. Download it from the release
   `postgresql-k8s-16.15-riscv64.1` and verify it, or build it as in
   chapter 4. The charm must be in your home directory, the `juju` snap
   cannot read other places. The names on the release page may differ
   from the names below, use the names that you see there:

   ```bash
   gh release download postgresql-k8s-16.15-riscv64.1 \
     --repo xypron/kubernetes-riscv64-images --dir ~
   cd ~
   gpg --verify postgresql-k8s_ubuntu@24.04-riscv64.charm.asc \
     postgresql-k8s_ubuntu@24.04-riscv64.charm
   ```

   The checksum of the tested charm is
   `6a92c8126dd9c217bb1392acc776e6495beeb235a635da7764971364f34d03c9`
   (`sha256sum`).

3. Deploy. The workload image must be **pulled from the registry** by
   Kubernetes. Do not import it with `ctr`. An imported image has no
   digest, and the refresh code of the charm fails in the hook
   `database-peers-relation-created` with
   `not enough values to unpack`. The charm needs persistent volumes, so
   enable `local-storage` first (chapter 1):

   ```bash
   juju add-model postgresql
   juju deploy ~/postgresql-k8s_ubuntu@24.04-riscv64.charm postgresql \
     --model postgresql \
     --resource postgresql-image=docker.io/xypron/charmed-postgresql:16.15-24.04_edge-riscv64.1 \
     --constraints arch=riscv64 --trust
   juju status --model postgresql
   ```

   After about two minutes the unit is `active`. A first state with the
   peer relations in `joining` is normal.

4. Test. The charm has no `get-password` action. The passwords are in the
   secret that is labelled `database-peers.postgresql.app`. They are
   stored in a shell variable here, so that they do not appear on the
   screen:

   ```bash
   juju secrets --model postgresql
   PW=$(juju show-secret --reveal --model postgresql <secret-id> |
     grep -m1 operator-password | sed -E 's/.*: *//')
   PGPASSWORD="$PW" psql -h <unit-address> -U operator -d postgres \
     -c 'select version()' \
     -c 'create table t(i int)' -c 'insert into t values (1),(2)' \
     -c 'select count(*) from t'
   ```

   `<unit-address>` is the address of the unit in `juju status`. The
   output shows `PostgreSQL 16.15 ... on riscv64-unknown-linux-gnu` and a
   count of 2.

To remove the application, for example to deploy again, use
`juju remove-application postgresql --destroy-storage --no-prompt`, and
wait until `juju status` shows an empty model. If the unit is in the state
`error`, the removal does not finish, add `--force`. Deploying while the
old application still exists fails with `application already exists`.

## 4. Building the binaries

Build on a riscv64 host with Ubuntu 26.04. The snap and the Cilium image
need about 24 GiB of RAM plus 24 GiB of swap. Builds that run in the
background should write to a file that you can read. `snapcraft` and `rockcraft` need a terminal; in a
session without one, start them as `script -qfec '<command>' <file>`.

1. Install the tools. Both build in LXD containers:

   ```bash
   sudo apt install git skopeo
   sudo snap install lxd
   sudo snap install snapcraft --classic
   sudo snap install rockcraft --classic
   sudo lxd init --auto
   sudo usermod --append --groups lxd $USER
   ```

   Log out and in again, so that the group `lxd` applies.

2. Build the snap. The release tag holds the riscv64 patches. The build takes
   about 1.5 hours:

   ```bash
   git clone https://github.com/xypron/k8s-snap.git
   cd k8s-snap
   git checkout v1.37.1-riscv64.1
   snapcraft --verbose
   ls -l k8s_*_riscv64.snap
   ```

   The result is `k8s_v1.37.1_riscv64.snap`. Install it as in step 1 of
   chapter 1, without the checksum.

3. Build the images. The repository
   [kubernetes-riscv64-images](https://github.com/xypron/kubernetes-riscv64-images)
   has one directory per image. Each has a script `build.sh` that fetches the
   upstream rock repository at a fixed commit, applies the riscv64 patches and
   runs `rockcraft pack`. The scripts take a working directory as the optional
   argument (default `~/rocks`):

   ```bash
   git clone https://github.com/xypron/kubernetes-riscv64-images.git
   cd kubernetes-riscv64-images
   ./coredns/build.sh
   ```

   The images and their build times:

   | Script | Images | Time |
   |---|---|---|
   | `pause/build.sh` | pause (no rockcraft, written as a tar directly) | minutes |
   | `coredns/build.sh` | coredns | 30 to 40 minutes |
   | `metrics-server/build.sh` | metrics-server | 30 minutes |
   | `cilium-operator-generic/build.sh` | cilium-operator-generic | 30 to 40 minutes |
   | `cilium/build.sh` | cilium, with Envoy; builds Bazel from source first | about 6 hours |
   | `csi/build.sh` | csi-node-driver-registrar, csi-provisioner, csi-resizer, csi-snapshotter | 30 to 40 minutes each |
   | `metallb/build.sh` | metallb-controller, metallb-speaker, frr, frr-k8s | 30 to 40 minutes each |
   | `rawfile-localpv/build.sh` | rawfile-localpv | 1 to 2.5 hours |

   Every script prints the path of the `.rock` files that it made. Transient
   download errors (for example `early EOF` from git) happen. Run the script
   again.

4. Make a tar of each rock, with the name that the snap asks for. The
   names and tags are in the file `images.tsv` of the repository, and
   `k8s list-images` prints them as well. For example for CoreDNS:

   ```bash
   skopeo copy oci-archive:coredns_1.14.7_riscv64.rock \
     docker-archive:coredns.tar:ghcr.io/canonical/coredns:1.14.7-ck0
   ```

   The `pause` script writes `pause/build/pause.tar` itself.

5. Import the tars into containerd as in step 3 of chapter 1, with
   `ctr images import <image>.tar` for each tar, before you enable the
   features.

6. Build the Juju images (`jujud-operator` and `charm-base`). The script
   `juju/build.sh` builds Juju from source at a fixed commit, and
   `juju/build-dqlite.sh` builds the static dqlite libraries that it
   needs. The packages that the scripts need are listed in their
   headers. A complete run from an empty directory takes about 20
   minutes. See `juju/RESULT.md` of the repository. A rare segmentation
   fault of the toolchain (kernel bug, LP: #2191597) needs a rerun. Import
   the tars with `juju/import.sh` as in chapter 2.

7. Build the rock `charmed-postgresql`. It stages the snap
   `charmed-postgresql` of the Snap Store, which has a riscv64 build. The
   build takes about 8 minutes:

   ```bash
   ./charmed-postgresql/build.sh
   ```

   Make a tar as in step 4 and publish it to a registry that your cluster
   can reach, for example your Docker Hub account with `publish.sh`.
   Deploy it from there with `--resource postgresql-image=...`, as in
   chapter 3. Do not import it with `ctr`.

8. Build the charm. It needs `charmcraft` (snap, classic) and LXD. The
   build takes about 75 minutes, most of it for the Rust compilation of
   the Python dependencies:

   ```bash
   sudo snap install charmcraft --classic
   ./postgresql-k8s/build.sh
   ```

   The script applies the riscv64 patches: the platform, the Rust toolchain
   for the Python dependencies, `assumes` for Juju 4 in `metadata.yaml`,
   and the architecture check of the charm library
   (`postgresql-k8s/patch-arch.py`). The result is
   `postgresql-k8s_ubuntu@24.04-riscv64.charm`. See
   `postgresql-k8s/RESULT.md`.

## Reference

Build host: titan2vm1 (Ubuntu 26.04, riscv64, 6 cores, 24 GiB RAM +
24 GiB swap), rockcraft 1.21.2 (snap, classic), LXD from snap, user in
the lxd group. rockcraft needs a tty, so run it under `script`.

| Image | Directory | Status on titan2vm1 |
|---|---|---|
| coredns 1.14.7-ck0 | coredns/ | running |
| metrics-server 0.9.0-ck0 | metrics-server/ | running |
| cilium-operator-generic 1.20.0-ck0 | cilium-operator-generic/ | running; no Delve on riscv64 |
| cilium 1.20.0-ck0 | cilium/ | running; riscv64-only variant on ubuntu@26.04 (no zig), BPF alignment patch, Envoy embedded (Bazel built from source); HTTP gateway tested, Wasm and ingress not |
| pause 3.10 | pause/ | no rock; docker.io/xypron/pause:3.10 retagged as ghcr.io/canonical/k8s-snap/pause:3.10 |
| csi-node-driver-registrar, csi-provisioner, csi-resizer, csi-snapshotter | csi/ | running (rawfile CSI node 4/4, controller 2/2); the volume test passed |
| metallb controller/speaker | metallb/ | running |
| frr, frr-k8s | metallb/ | built and imported; not started (frr and frr-k8s are for the BGP mode) |
| rawfile-localpv 0.8.3-ck5 | rawfile-localpv/ | running; grpcio needs libatomic (2h20 first build, 1h15 later) |
| jujud-operator 4.1-beta3, charm-base ubuntu-24.04 (Juju, not a rock) | juju/ | controller bootstrapped and active; podman build, about 20 minutes |
| charmed-postgresql 16.15 (rock) | charmed-postgresql/ | running as the workload of the charm; about 8 minutes |
| postgresql-k8s 16.15 (charm, not an image) | postgresql-k8s/ | active, psql test passed; about 75 minutes |

The snap pins the image names in its images.txt
(/snap/k8s/current/images.txt); a rock must carry exactly that
reference. Cilium is 1.20.0 because the snap (k8sd chart cilium-1.20.0)
and the newest cilium-rocks recipe use it; upstream is at 1.20.4.

### Make a tar and import it

    skopeo copy oci-archive:<name>_<ver>_riscv64.rock \
      docker-archive:<name>.tar:ghcr.io/canonical/<name>:<tag>
    sudo /snap/k8s/current/bin/ctr \
      --address /run/containerd/containerd.sock \
      -n k8s.io images import <name>.tar

A tar copied to /var/snap/k8s/common/images was not picked up.

### Lessons

* Patch form for the Pro-only package: `- on riscv64: []` and
  `- else: [openssl-fips-module-3]`. craft-grammar `try:` does not work.
* Recipes download Go modules and git sources at build time. Transient
  git errors (early EOF) happen: just rerun.
* Builds take 30-40 minutes; use a background job and poll the
  `script` output file: `tr '\r' '\n' < out | grep -av '(.*s)$'`.

### Layout

Each directory holds the patches, `build.sh` and `RESULT.md`.
The built tar files are in `<name>/build/` and are not tracked by git
(see `.gitignore`). The tar name is the image name; the reference
inside is the one that the snap expects.
