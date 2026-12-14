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