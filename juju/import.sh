#!/bin/bash
# Import the Juju operator images from Docker Hub into the containerd of
# the k8s snap, before 'juju bootstrap'. Run on the riscv64 node.
# Every image is imported under the names that Juju asks for:
#   ghcr.io/juju/<image>   (pods that the controller agent creates)
#   us-central1-docker.pkg.dev/gothic-list-89514/juju-testing/juju/<image>
#                          (first pod; default of the juju 4.1-beta3 snap)
# Import BEFORE the bootstrap: a pod that is already in ImagePullBackOff
# pulls the registry index (no riscv64) over an imported tag, see
# RESULT.md.
# Needs: skopeo, sudo. Usage: [HUBUSER=<user>] ./import.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
HUBUSER="${HUBUSER:-xypron}"
CTR=(sudo /snap/k8s/current/bin/ctr
  --address /run/containerd/containerd.sock -n k8s.io)
ALT=us-central1-docker.pkg.dev/gothic-list-89514/juju-testing/juju
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

while IFS=$'\t' read -r repo tar ref tag; do
  case "$ref" in ghcr.io/juju/*) ;; *) continue ;; esac
  src="docker.io/$HUBUSER/$repo:$tag"
  digest=$(awk -F'\t' -v d="$src" '$2 == d { x = $3 } END { print x }' \
    "$HERE/../published.tsv")
  [ -z "$digest" ] || src="docker.io/$HUBUSER/$repo@$digest"
  for name in "$ref" "$ALT/${ref#ghcr.io/juju/}"; do
    "${CTR[@]}" images rm "$name" >/dev/null 2>&1 || true
    echo "fetch $src -> $name"
    skopeo copy --override-arch riscv64 --override-os linux \
      "docker://$src" "docker-archive:$TMP/img.tar:$name"
    "${CTR[@]}" images import "$TMP/img.tar"
    rm -f "$TMP/img.tar"
  done
done <"$HERE/../images.tsv"
"${CTR[@]}" images ls | grep -E 'jujud-operator|charm-base' | cut -c1-175
