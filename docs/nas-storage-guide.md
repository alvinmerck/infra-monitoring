# ReadyNAS NFS Storage Setup Guide

This guide walks you through configuring an NFS share on your Netgear ReadyNAS (10TB) to serve as persistent storage for Prometheus and Loki on `10.128.53.10`.

---

## 1. Network Prerequisites
* **ReadyNAS IP**: Ensure your ReadyNAS has a static IP on VLAN 3 (`10.128.3.x`).
* **VLAN Routing**: Gateway ACL Rule #10 permits traffic between `10.128.53.10` and your ReadyNAS.

---

## 2. Creating the Share in ReadyNAS OS 6 / FrontView

1. Log into your ReadyNAS admin web interface (`https://10.128.3.x/admin`).
2. Navigate to **Shares**.
3. Click **New Share** (or use an existing share):
   * **Share Name**: `monitoring` (or `data/monitoring`)
   * Select your RAID Volume / Data Pool.
4. Click the gear icon next to the share and select **Settings**.
5. Switch to the **Network Access** tab:
   * Select **NFS**.
   * Toggle **NFS** to **ON**.
6. Configure NFS Permissions:
   * **Host Access**: Add `10.128.53.10` (or `10.128.53.0/24`).
   * **Access Type**: `Read/Write`.
   * **Root Squashing**: Set to **No Root Squash** (or ensure UID 65534 / UID 10001 can write).
7. Click **Apply / Save**.

---

## 3. Mounting the Share on `10.128.53.10`

Run the included automated setup script:

```bash
cd /opt/infra-monitoring
sudo ./scripts/setup_nfs_mount.sh --nas-ip 10.128.3.X --nas-share /data/monitoring
```

The script will:
1. Verify network connectivity to the ReadyNAS.
2. Install `nfs-common` if not present.
3. Mount the share to `/mnt/nas-monitoring`.
4. Create the required Prometheus and Loki storage folders with the correct ownership permissions.
5. Append a persistent, network-safe entry to `/etc/fstab` with `_netdev,nofail,hard,intr` options so the system boots safely even if the NAS is temporarily offline.
