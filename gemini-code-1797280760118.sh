mkdir -p \
  metadata \
  repos/stack-dev-ide \
  repos/stack-anaconda-ai \
  repos/infra-incus-docker \
  repos/infra-windows-lab \
  repos/agent-self-improver \
  scripts \
  backups \
  work

cat <<'EOF' > .gitignore
.env
*.iso
*.qcow2
*.tar.gz
*.gpg
work/
.metaflow/
__pycache__/
EOF

cat <<'EOF' > metadata/rebuild_manifest.json
{
  "schema_version": 1,
  "repos": {
    "dev_ide": "repos/stack-dev-ide",
    "anaconda_ai": "repos/stack-anaconda-ai",
    "incus_docker": "repos/infra-incus-docker",
    "windows_lab": "repos/infra-windows-lab",
    "self_improver": "repos/agent-self-improver"
  },
  "windows_lab": {
    "win11_pro_vm": "win11-pro-workstation",
    "win_server_vm": "win-server-net-core",
    "lab_bridge": "incuswinbr0",
    "lab_subnet": "10.210.0.1/24"
  },
  "last_action": "init",
  "last_status": "ready",
  "learned_notes": []
}
EOF

cat <<'EOF' > repos/stack-dev-ide/Dockerfile
FROM codercom/code-server:latest

USER root
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl ca-certificates git jq gnupg python3 python3-pip openssh-client \
    && pip3 install --no-cache-dir --break-system-packages metaflow pyyaml \
    && rm -rf /var/lib/apt/lists/*

USER coder
WORKDIR /home/coder/workspace
EOF

cat <<'EOF' > repos/infra-incus-docker/setup_incus_host.sh
#!/usr/bin/env bash
set -euo pipefail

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

echo "[3/3] Listing Incus networks..."
incus network list
EOF

cat <<'EOF' > repos/infra-windows-lab/provision_windows_vms.sh
#!/usr/bin/env bash
set -euo pipefail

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
EOF

cat <<'EOF' > repos/infra-windows-lab/configure_win_network_server.ps1
param(
    [string]$InterfaceAlias = "Ethernet",
    [string]$IPAddress = "10.210.0.10",
    [int]$PrefixLength = 24,
    [string]$DefaultGateway = "10.210.0.1",
    [string]$DnsServer = "127.0.0.1"
)

New-NetIPAddress -InterfaceAlias $InterfaceAlias -IPAddress $IPAddress -PrefixLength $PrefixLength -DefaultGateway $DefaultGateway -ErrorAction SilentlyContinue
Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses @($DnsServer, "1.1.1.1")
Install-WindowsFeature -Name DNS, DHCP, Routing -IncludeManagementTools
Add-DhcpServerv4Scope -Name "IncusWindowsLab" -StartRange 10.210.0.100 -EndRange 10.210.0.200 -SubnetMask 255.255.255.0 -State Active -ErrorAction SilentlyContinue
Set-DhcpServerv4OptionValue -ScopeId 10.210.0.0 -Router $DefaultGateway -DnsServer $IPAddress
EOF

cat <<'EOF' > repos/agent-self-improver/learn_and_recreate.py
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from metaflow import FlowSpec, Parameter, step

MANIFEST_PATH = Path("metadata/rebuild_manifest.json")


class SelfImprovingRebuildFlow(FlowSpec):
    lesson = Parameter("lesson", default="Verified Incus bridge and Windows VM baseline state.")
    propose_branch = Parameter("propose-branch", default=False)

    @step
    def start(self):
        self.manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
        self.has_incus = subprocess.run(["which", "incus"], capture_output=True).returncode == 0
        self.has_docker = subprocess.run(["which", "docker"], capture_output=True).returncode == 0
        self.next(self.update_knowledge)

    @step
    def update_knowledge(self):
        now = datetime.now(timezone.utc).isoformat()
        self.manifest["updated_at_utc"] = now
        self.manifest["last_action"] = "self_improve_cycle"
        self.manifest["last_status"] = "verified"
        self.manifest["host_capabilities"] = {
            "incus": self.has_incus,
            "docker": self.has_docker,
        }
        self.manifest.setdefault("learned_notes", []).append(
            {"timestamp_utc": now, "note": self.lesson}
        )
        MANIFEST_PATH.write_text(json.dumps(self.manifest, indent=2) + "\n", encoding="utf-8")
        self.next(self.branch_proposal)

    @step
    def branch_proposal(self):
        if self.propose_branch:
            branch_name = f"agent-learn-{datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S')}"
            subprocess.run(["git", "checkout", "-b", branch_name], check=True)
            subprocess.run(["git", "add", str(MANIFEST_PATH)], check=True)
            subprocess.run(["git", "commit", "-m", f"Agent learned update: {self.lesson[:60]}"], check=True)
            self.created_branch = branch_name
        else:
            self.created_branch = None
        self.next(self.end)

    @step
    def end(self):
        print(f"Manifest updated (incus={self.has_incus}, docker={self.has_docker}, branch={self.created_branch})")


if __name__ == "__main__":
    SelfImprovingRebuildFlow()
EOF

cat <<'EOF' > scripts/sync_cloud_state.sh
#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-pull}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p backups work

case "$MODE" in
  pull)
    git pull --ff-only || true
    LATEST_GPG="$(ls -t backups/cloud-state-*.tar.gz.gpg 2>/dev/null | head -n 1 || true)"
    if [ -n "$LATEST_GPG" ] && [ -n "${BACKUP_PASSPHRASE:-}" ]; then
      DEC="work/restored.tar.gz"
      gpg --batch --yes --passphrase "$BACKUP_PASSPHRASE" -o "$DEC" -d "$LATEST_GPG"
      tar -xzf "$DEC" -C work
      rm -f "$DEC"
      echo "Restored $LATEST_GPG into work/"
    fi
    cat metadata/rebuild_manifest.json
    ;;
  push)
    TS="$(date +%Y%m%d-%H%M%S)"
    ARCHIVE="backups/cloud-state-${TS}.tar.gz"
    tar -czf "$ARCHIVE" agent.md metadata/rebuild_manifest.json repos/ scripts/
    if [ -n "${BACKUP_PASSPHRASE:-}" ]; then
      gpg --batch --yes --symmetric --cipher-algo AES256 --passphrase "$BACKUP_PASSPHRASE" -o "${ARCHIVE}.gpg" "$ARCHIVE"
      rm -f "$ARCHIVE"
      echo "Encrypted backup created: ${ARCHIVE}.gpg"
    fi
    git add agent.md .gitignore metadata/rebuild_manifest.json repos/ scripts/
    if ! git diff --cached --quiet; then
      git commit -m "Sync cloud state & rebuild manifest (${TS})"
      git push
    else
      echo "No tracked changes to push."
    fi
    ;;
  *)
    echo "Usage: $0 {pull|push}"
    exit 1
    ;;
esac
EOF

chmod +x repos/infra-incus-docker/setup_incus_host.sh repos/infra-windows-lab/provision_windows_vms.sh scripts/sync_cloud_state.sh
echo "All files materialized."