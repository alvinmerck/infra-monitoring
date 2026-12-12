#!/usr/bin/env bash
# ==============================================================================
# Daily Config & SQLite Backup to ReadyNAS (/data/backups/observability/)
# ==============================================================================
# Run via cron on CT 127 (e.g., 30 2 * * * /opt/infra-monitoring/scripts/backup_configs.sh)
# Backs up all config-as-code files + consistent SQLite snapshots of Grafana and
# Uptime Kuma. Volatile TSDB/log data on /var/lib/observability is intentionally
# excluded to keep backups tiny (~few MB) and fast.
# ==============================================================================
set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-/opt/infra-monitoring}"
BACKUP_ROOT="${NAS_BACKUPS_MOUNT:-/mnt/nas-backups}/observability"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-14}"
STAMP="$(date +%Y-%m-%d_%H%M)"
STAGE="$(mktemp -d /tmp/obs-backup-XXXXXX)"

trap 'rm -rf "${STAGE}"' EXIT

mkdir -p "${BACKUP_ROOT}"

# 1. Archive configs, provisioning YAML, compose, and scripts (skip live data/)
tar -czf "${STAGE}/configs.tar.gz" \
  --exclude='data' \
  --exclude='old-infra' \
  --exclude='.git' \
  -C "${PROJECT_DIR}" .

# 2. Consistent online SQLite backups (safe while Grafana & Kuma are running)
if [[ -f "${PROJECT_DIR}/data/grafana/grafana.db" ]]; then
  sqlite3 "${PROJECT_DIR}/data/grafana/grafana.db" ".backup '${STAGE}/grafana.db'"
fi

if [[ -f "${PROJECT_DIR}/data/uptime-kuma/kuma.db" ]]; then
  sqlite3 "${PROJECT_DIR}/data/uptime-kuma/kuma.db" ".backup '${STAGE}/kuma.db'"
fi

# 3. Bundle to ReadyNAS
ARCHIVE="${BACKUP_ROOT}/observability-${STAMP}.tar.gz"
tar -czf "${ARCHIVE}" -C "${STAGE}" .
echo "[OK] Backup written to ${ARCHIVE} ($(du -h "${ARCHIVE}" | cut -f1))"

# 4. Prune old archives
find "${BACKUP_ROOT}" -type f -name "observability-*.tar.gz" -mtime "+${RETENTION_DAYS}" -delete
