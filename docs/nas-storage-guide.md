# Storage & ReadyNAS Backup Guide (CT 127)

This guide explains the **hot local SSD (`mp0`, `backup=0`) + cold ReadyNAS (`/data/logs`, `/data/backups`)** storage architecture for **CT 127 (`observability`, `10.128.53.11/24`)**.

---

## 1. Audited Storage Topology

| Storage | Location | Capacity / Free | Role for CT 127 |
| :--- | :--- | :--- | :--- |
| **`local-lvm`** (NUC SSD) | `pve-01` local thinpool | 130.1 GiB (~40 GiB free) | `rootfs` (18 GB, `backup=1`) + `mp0` (16 GB, `backup=0`) for hot TSDB & logs |
| **`ReadyNAS`** (NFS v4.1) | `10.128.3.2:/data/core` → `/mnt/pve/ReadyNAS` | 10.90 TiB (~3.46 TiB free) | Bind-mounted `/data/logs` & `/data/backups` for cold archives & daily config/SQLite backups |

---

## 2. Why Hot TSDB/Logs Live on `local-lvm` (`mp0`, `backup=0`) Instead of Direct NFS

1. **No NFS Locking / Latency Failures:** Active TSDB writes, WAL syncs, and log compactions run smoothly on local SSD without risking stale NFS handles or ReadyNAS spindle contention.
2. **Zero `vzdump` Bloat:** Setting `backup=0` on `mp0` (`/var/lib/observability`) ensures Proxmox's nightly `vzdump` backs up **only** CT 127's `rootfs` (configs + Grafana/Kuma SQLite DBs), instead of archiving 4+ GB of volatile TSDB blocks every night like the old CT 125 setup did.
3. **Strict Disk Caps:** VictoriaLogs enforces `--retention.maxDiskSpaceUsageBytes=10GiB` + `60d` retention, and VictoriaMetrics compresses 90 days of homelab metrics into ~1–3 GB — guaranteeing the 16 GB `mp0` disk cannot fill.

---

## 3. ReadyNAS Bind Mounts for Unprivileged CT 127

Because CT 127 is an **unprivileged LXC (`unprivileged: 1`)**, it cannot run `mount -t nfs` directly. Instead, reuse `pve-01`'s existing ReadyNAS NFS v4.1 mount (`/mnt/pve/ReadyNAS`) via `/etc/pve/lxc/127.conf`:

```bash
# Run on root@pve-01:
mkdir -p /mnt/pve/ReadyNAS/logs/archive /mnt/pve/ReadyNAS/backups/observability

# Grant CT 127 unprivileged root (container UID 0 -> host UID 100000) write access
# (Falls back to chmod 777 if ReadyNAS enforces NFS root_squash)
chown -R 100000:100000 /mnt/pve/ReadyNAS/logs/archive /mnt/pve/ReadyNAS/backups/observability \
  || chmod -R 777 /mnt/pve/ReadyNAS/logs/archive /mnt/pve/ReadyNAS/backups/observability

cat >> /etc/pve/lxc/127.conf <<'EOF'
lxc.mount.entry: /mnt/pve/ReadyNAS/logs mnt/nas-logs none bind,create=dir,rw 0 0
lxc.mount.entry: /mnt/pve/ReadyNAS/backups mnt/nas-backups none bind,create=dir,rw 0 0
EOF
```

Inside CT 127, these appear at:
- `/mnt/nas-logs/` → ReadyNAS `/data/logs/` (matches the existing `/data/logs/archive` directory)
- `/mnt/nas-backups/observability/` → ReadyNAS `/data/backups/observability/`

Verify inside CT 127:
```bash
df -h / /var/lib/observability /mnt/nas-logs /mnt/nas-backups
touch /mnt/nas-backups/observability/.write_test && rm -f /mnt/nas-backups/observability/.write_test && echo "OK"
```

---

## 4. Automated Daily Config & SQLite Backups

`scripts/backup_configs.sh` runs via cron on CT 127 (`02:30` daily) and uses `sqlite3 .backup` for safe, lock-free online snapshots of Grafana and Uptime Kuma alongside `/opt/infra-monitoring/` config files:

```bash
# Test manually inside CT 127:
/opt/infra-monitoring/scripts/backup_configs.sh
ls -lh /mnt/nas-backups/observability/
```

Retention defaults to **14 days** (`BACKUP_RETENTION_DAYS=14`).

### ReadyNAS Permissions Troubleshooting
If writes to `/mnt/nas-backups/observability` fail with `Permission denied`:
1. On ReadyNAS (`https://10.128.3.2/admin`) → **Shares → `core` → Settings → Network Access → NFS**, confirm `10.128.42.10` (`pve-01`) has **Read/Write** access.
2. On `pve-01`, ensure `/mnt/pve/ReadyNAS/backups/observability` and `/mnt/pve/ReadyNAS/logs/archive` are writable by UID `100000` (CT 127 root) or `chmod 775` / `777` if ReadyNAS enforces `root_squash`.
