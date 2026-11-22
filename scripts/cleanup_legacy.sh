#!/usr/bin/env bash
# ==============================================================================
# Cleanup Legacy Unmaintained Monitoring Containers
# ==============================================================================
set -euo pipefail

echo "=========================================================="
echo "Legacy Monitoring Cleanup Helper"
echo "=========================================================="

echo "Existing running containers:"
docker ps --format "table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}"

echo ""
read -p "Do you want to stop and remove all legacy monitoring containers? (y/N): " -r CONFIRM

if [[ "$CONFIRM" =~ ^[Yy]$ ]]; then
  # Target common legacy container names
  TARGETS=(
    "prometheus"
    "grafana"
    "loki"
    "promtail"
    "omada-exporter"
    "node-exporter"
  )

  for c in "${TARGETS[@]}"; do
    if docker ps -a --format '{{.Names}}' | grep -Eq "^${c}\$"; then
      echo "Stopping and removing container: ${c}..."
      docker stop "${c}" 2>/dev/null || true
      docker rm "${c}" 2>/dev/null || true
    fi
  done

  echo "Pruning dangling volumes and networks..."
  docker network prune -f 2>/dev/null || true

  echo "Cleanup finished."
else
  echo "Cancelled by user."
fi
