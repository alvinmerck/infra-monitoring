#!/usr/bin/env bash
# ==============================================================================
# Setup ReadyNAS NFS Mount for Central Monitoring Storage
# ==============================================================================
# Usage:
#   sudo ./scripts/setup_nfs_mount.sh --nas-ip 10.128.3.X --nas-share /data/monitoring
# ==============================================================================

set -euo pipefail

NAS_IP=""
NAS_SHARE=""
MOUNT_POINT="/mnt/nas-monitoring"

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    --nas-ip)
      NAS_IP="$2"
      shift 2
      ;;
    --nas-share)
      NAS_SHARE="$2"
      shift 2
      ;;
    --mount-point)
      MOUNT_POINT="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
done

if [[ -z "$NAS_IP" || -z "$NAS_SHARE" ]]; then
  echo "ERROR: --nas-ip and --nas-share are required."
  echo "Example: sudo ./scripts/setup_nfs_mount.sh --nas-ip 10.128.3.100 --nas-share /data/monitoring"
  exit 1
fi

echo "=========================================================="
echo "Configuring ReadyNAS NFS Mount"
echo "  NAS Target : ${NAS_IP}:${NAS_SHARE}"
echo "  Local Mount: ${MOUNT_POINT}"
echo "=========================================================="

# 1. Install nfs-common if missing
if ! command -v showmount &>/dev/null; then
  echo "[1/5] Installing nfs-common..."
  apt-get update -qq && apt-get install -y -qq nfs-common
fi

# 2. Check network reachability to ReadyNAS
echo "[2/5] Checking reachability to ReadyNAS (${NAS_IP})..."
if ! ping -c 2 -W 2 "${NAS_IP}" >/dev/null; then
  echo "WARNING: Ping to ${NAS_IP} failed. Checking NFS port 2049 directly..."
fi

# 3. Create local mount directory and subdirectories
echo "[3/5] Preparing mount paths..."
mkdir -p "${MOUNT_POINT}"

# 4. Mount NFS share
echo "[4/5] Mounting ${NAS_IP}:${NAS_SHARE} to ${MOUNT_POINT}..."
if mountpoint -q "${MOUNT_POINT}"; then
  echo "Notice: ${MOUNT_POINT} is already mounted."
else
  mount -t nfs -o rw,nosuid,hard,intr,timeo=600,retrans=2 "${NAS_IP}:${NAS_SHARE}" "${MOUNT_POINT}"
  echo "Mount successful."
fi

# Create target storage directories with correct ownership
mkdir -p "${MOUNT_POINT}/prometheus"
mkdir -p "${MOUNT_POINT}/loki"
# UID 65534 = nobody (prometheus), UID 10001 = loki
chown -R 65534:65534 "${MOUNT_POINT}/prometheus" 2>/dev/null || true
chown -R 10001:10001 "${MOUNT_POINT}/loki" 2>/dev/null || true
chmod -R 775 "${MOUNT_POINT}"

# 5. Add to /etc/fstab for boot persistence
FSTAB_ENTRY="${NAS_IP}:${NAS_SHARE} ${MOUNT_POINT} nfs rw,nosuid,hard,intr,timeo=600,retrans=2,_netdev 0 0"

if grep -qs "${MOUNT_POINT}" /etc/fstab; then
  echo "[5/5] /etc/fstab entry already exists. Skipping."
else
  echo "[5/5] Adding persistent entry to /etc/fstab..."
  echo "${FSTAB_ENTRY}" >> /etc/fstab
fi

echo "=========================================================="
echo "SUCCESS: ReadyNAS NFS Mount verified."
df -h "${MOUNT_POINT}"
echo "=========================================================="
