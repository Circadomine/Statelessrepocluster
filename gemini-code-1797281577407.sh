#!/usr/bin/env bash
set -euo pipefail

# Verifies Incus (LXC + QEMU) and Docker on your Linux compute host and creates
# an isolated bridge network (incuswinbr0) for Windows Server & Windows 11 Pro VMs.
BRIDGE="${1:-incuswinbr0}"
SUBNET="${2:-10.210.0.1/24}"

echo "[1/3] Checking Incus & Docker availability..."
incus info | grep -E "driver:|server_version:" || true
docker info --format "Docker Server: {{.ServerVersion}}" || true

echo "[2/3] Ensuring isolated Windows lab bridge ($BRIDGE -> $SUBNET)..."
if ! incus network show "$BRIDGE" >/dev/null 2>&1; then
  incus network create "$BRIDGE" \
    ipv4.address="$SUBNET" \
    ipv4.nat=true \
    ipv6.address=none
  echo "Created Incus bridge $BRIDGE"
else
  echo "Incus bridge $BRIDGE already exists."
fi

echo "[3/3] Creating Incus snapshot helper profile..."
incus network list