#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   export ADMIN_PASSWORD='YourStrongLabPassword!'
#   export WIN11_PRODUCT_KEY='XXXXX-XXXXX-XXXXX-XXXXX-XXXXX'
#   export SERVER_IMAGE_NAME='Windows Server 2022 SERVERSTANDARD'
#   sudo -E ./repos/infra-windows-lab/repack_windows_isos.sh \
#     /var/lib/incus/isos/WinServerEval.iso \
#     /var/lib/incus/isos/Win11Pro.iso

RAW_SERVER_ISO="${1:-/var/lib/incus/isos/WinServerEval.iso}"
RAW_WIN11_ISO="${2:-/var/lib/incus/isos/Win11Pro.iso}"
OUT_DIR="/var/lib/incus/isos"
WORK_DIR="$(pwd)/work/unattend"
TPL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/templates" && pwd)"

: "${ADMIN_PASSWORD:?Set ADMIN_PASSWORD before running}"
: "${WIN11_PRODUCT_KEY:?Set WIN11_PRODUCT_KEY before running}"
SERVER_IMAGE_NAME="${SERVER_IMAGE_NAME:-Windows Server 2022 SERVERSTANDARD}"

mkdir -p "$WORK_DIR" "$OUT_DIR"
trap 'rm -rf "$WORK_DIR"' EXIT

if [ -f "$RAW_SERVER_ISO" ]; then
  sed \
    -e "s|__ADMIN_PASSWORD__|${ADMIN_PASSWORD}|g" \
    -e "s|__SERVER_IMAGE_NAME__|${SERVER_IMAGE_NAME}|g" \
    "$TPL_DIR/Autounattend-WinServer.xml.tpl" > "$WORK_DIR/Autounattend-WinServer.xml"

  distrobuilder repack-windows "$RAW_SERVER_ISO" "$OUT_DIR/WinServerEval-incus.iso" \
    --windows-version=w2k22 \
    --overlay="$WORK_DIR/Autounattend-WinServer.xml:Autounattend.xml"
  echo "Repacked unattended Windows Server ISO -> $OUT_DIR/WinServerEval-incus.iso"
else
  echo "Skipping Server ISO (not found at $RAW_SERVER_ISO)"
fi

if [ -f "$RAW_WIN11_ISO" ]; then
  sed \
    -e "s|__ADMIN_PASSWORD__|${ADMIN_PASSWORD}|g" \
    -e "s|__WIN11_PRODUCT_KEY__|${WIN11_PRODUCT_KEY}|g" \
    "$TPL_DIR/Autounattend-Win11Pro.xml.tpl" > "$WORK_DIR/Autounattend-Win11Pro.xml"

  distrobuilder repack-windows "$RAW_WIN11_ISO" "$OUT_DIR/Win11Pro-incus.iso" \
    --windows-version=w11 \
    --overlay="$WORK_DIR/Autounattend-Win11Pro.xml:Autounattend.xml"
  echo "Repacked unattended Windows 11 Pro ISO -> $OUT_DIR/Win11Pro-incus.iso"
else
  echo "Skipping Win11 Pro ISO (not found at $RAW_WIN11_ISO)"
fi