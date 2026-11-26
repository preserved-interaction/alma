#!/bin/bash
# Builds WebKit and the Alma Flatpak on a throwaway Hetzner Cloud server,
# copies the artifacts back, and deletes the server. See docs/VM-BUILD.md.
set -euo pipefail

REF="${1:-$(git rev-parse --abbrev-ref HEAD)}"
SERVER_TYPE="${ALMA_VM_TYPE:-ccx53}"
LOCATION="${ALMA_VM_LOCATION:-fsn1}"
IMAGE="${ALMA_VM_IMAGE:-ubuntu-24.04}"
SSH_KEY="${ALMA_VM_SSH_KEY:?set ALMA_VM_SSH_KEY to the name of an SSH key in your Hetzner project}"
REPO_URL="${ALMA_REPO_URL:-https://github.com/preserved-interaction/alma}"
KEEP_ON_FAILURE="${ALMA_VM_KEEP_ON_FAILURE:-0}"

REPO_ROOT="$(git rev-parse --show-toplevel)"
WEBKIT_SHA="$(git -C "$REPO_ROOT" rev-parse "$REF:app/src/core_module/third_party/WebKit")"
WEBKIT_SHORT="${WEBKIT_SHA:0:12}"
RUNTIME_VERSION="$(sed -n 's/^set(FLATPAK_RUNTIME_VERSION "\(.*\)")/\1/p' "$REPO_ROOT/Manifest.cmake")"
SERVER_NAME="alma-build-$(date +%Y%m%d-%H%M%S)"
OUT_DIR="$REPO_ROOT/artifacts/$WEBKIT_SHORT"
PREFIX_TARBALL="webkit-prefix-$WEBKIT_SHORT-gnome$RUNTIME_VERSION-$(uname -m).tar.zst"
PRESET="flatpak-webkit-release"

command -v hcloud >/dev/null || { echo "hcloud CLI not found, see docs/VM-BUILD.md"; exit 1; }
git -C "$REPO_ROOT" ls-remote --exit-code "$REPO_URL" "$REF" >/dev/null || {
    echo "$REF is not pushed to $REPO_URL. The server clones from GitHub, so push first."
    exit 1
}

teardown() {
    local exit_code=$?
    if [ "$exit_code" -ne 0 ] && [ "$KEEP_ON_FAILURE" = "1" ]; then
        echo "Build failed. Server $SERVER_NAME is still running and still billing."
        echo "Delete it with: hcloud server delete $SERVER_NAME"
        exit "$exit_code"
    fi
    hcloud server delete "$SERVER_NAME" >/dev/null 2>&1 || true
    echo "Deleted $SERVER_NAME."
    exit "$exit_code"
}
trap teardown EXIT

echo "Creating $SERVER_TYPE server $SERVER_NAME in $LOCATION for WebKit $WEBKIT_SHORT..."
hcloud server create \
    --name "$SERVER_NAME" \
    --type "$SERVER_TYPE" \
    --location "$LOCATION" \
    --image "$IMAGE" \
    --ssh-key "$SSH_KEY" \
    --label purpose=alma-build \
    --user-data-from-file "$REPO_ROOT/scripts/vm-cloud-init.yml" >/dev/null

SERVER_IP="$(hcloud server ip "$SERVER_NAME")"
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ServerAliveInterval=30)
remote() { ssh "${SSH_OPTS[@]}" "root@$SERVER_IP" "$@"; }

echo "Waiting for ssh and cloud-init on $SERVER_IP..."
until remote true 2>/dev/null; do sleep 5; done
remote cloud-init status --wait

remote bash -s -- "$REPO_URL" "$REF" "$PRESET" "$PREFIX_TARBALL" <<'REMOTE'
set -euo pipefail
REPO_URL="$1"; REF="$2"; PRESET="$3"; PREFIX_TARBALL="$4"
export ALMA_BUILD_CPUS="0-$(( $(nproc) - 1 ))"

git clone --branch "$REF" --depth 1 "$REPO_URL" /root/alma
cd /root/alma
git submodule update --init --depth 1

cmake --preset "$PRESET"

FLATPAK_DIR="build/$PRESET/install"
flatpak build --share=network --filesystem=/root/alma "$FLATPAK_DIR" cmake --build "/root/alma/build/$PRESET/build" --target WebKit_ExternalProject
tar --zstd -cf "/root/$PREFIX_TARBALL" -C "$FLATPAK_DIR/files" .

cmake --build --preset "$PRESET"
REMOTE

mkdir -p "$OUT_DIR"
scp "${SSH_OPTS[@]}" \
    "root@$SERVER_IP:/root/$PREFIX_TARBALL" \
    "root@$SERVER_IP:/root/alma/install/$PRESET/alma.flatpak" \
    "$OUT_DIR/"

echo "Artifacts in $OUT_DIR:"
ls -lh "$OUT_DIR"
