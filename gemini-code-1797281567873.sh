#!/usr/bin/env bash
set -euo pipefail

# Provisions Incus VMs for:
#   1) Windows Server Evaluation (DNS / DHCP / AD / RRAS Network Server)
#   2) Windows 11 Pro (Licensed Workstation)
# Prerequisites on KVM Linux host:
#   - Repacked VirtIO ISOs created via:
#     sudo distrobuilder repack-windows WinServerEval.iso WinServerEval-incus.iso
#     sudo distrobuilder repack-windows Win11Pro.iso Win11Pro-incus.iso

BRIDGE="${BRIDGE:-incuswinbr0}"
SERVER_VM="${SERVER_VM:-win-server-net-core}"
WIN11_VM="${WIN11_VM:-win11-pro-workstation}"
SERVER_ISO="${SERVER_ISO:-/var/lib/incus/isos/WinServerEval-incus.iso}"
WIN11_ISO="${WIN11_ISO:-/var/lib/incus/isos/Win11Pro-incus.iso}"

create_win_vm() {
  local name="$1"
  local iso="$2"
  local cpus="$3"
  local mem="$4"
  local disk="$5"
  local secureboot="$6"

  if incus info "$name" >/dev/null 2>&1; then
    echo "VM $name already exists; skipping init."
    return 0
  fi

  if [ ! -f "$iso" ]; then
    echo "ERROR: Repacked ISO not found at $iso"
    echo "Run: sudo distrobuilder repack-windows <original.iso> $iso"
    exit 1
  fi

  incus init "$name" --empty --vm
  incus config set "$name" limits.cpu="$cpus" limits.memory="$mem" security.secureboot="$secureboot"
  incus config device override "$name" root size="$disk" io.bus=nvme
  incus config device add "$name" vtpm tpm path=/dev/tpm0
  incus config device add "$name" eth0 nic network="$BRIDGE" name=eth0
  incus config device add "$name" install disk source="$iso" io.bus=usb boot.priority=10
  echo "Initialized VM $name (CPU=$cpus, RAM=$mem, Disk=$disk, Bridge=$BRIDGE)"
}

create_win_vm "$SERVER_VM" "$SERVER_ISO" "4" "8GiB" "80GiB" "true"
create_win_vm "$WIN11_VM" "$WIN11_ISO" "4" "8GiB" "85GiB" "true"

echo "Next steps:"
echo "  1. Start VM: incus start $SERVER_VM --console=vga"
echo "  2. Complete Windows setup, then detach ISO: incus config device remove $SERVER_VM install"
echo "  3. Snapshot clean baseline: incus snapshot create $SERVER_VM clean-baseline"