#!/usr/bin/env bash
# ==============================================================================
# Deploy Infra Monitoring Stack
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

cd "${PROJECT_DIR}"

echo "=========================================================="
echo "Deploying Infra Monitoring Stack on 10.128.53.10"
echo "=========================================================="

# 1. Check for .env file
if [[ ! -f ".env" ]]; then
  echo "ERROR: .env file not found. Copy .env.example to .env and configure credentials first."
  exit 1
fi

# 2. Check if ReadyNAS storage mount exists
source .env
NAS_PATH="${NAS_MOUNT_ROOT:-/mnt/nas-monitoring}"

if ! mountpoint -q "${NAS_PATH}"; then
  echo "WARNING: ${NAS_PATH} is not an active mountpoint."
  echo "If ReadyNAS is not mounted yet, data will write to the local root disk."
  read -p "Continue anyway? (y/N): " -r CONFIRM
  if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo "Aborting deployment. Run ./scripts/setup_nfs_mount.sh first."
    exit 1
  fi
fi

# 3. Create local directories for Grafana SQLite db
mkdir -p ./data/grafana
chown -R 472:472 ./data/grafana 2>/dev/null || true

# 4. Pull and Start Services
echo "Pulling latest container images..."
docker compose pull

echo "Starting services..."
docker compose up -d

echo "=========================================================="
echo "Deployment Complete!"
echo "Services:"
docker compose ps
echo ""
echo "Grafana Web UI: http://10.128.53.10:3000"
echo "Syslog Listener: 10.128.53.10:514 (UDP/TCP)"
echo "=========================================================="
