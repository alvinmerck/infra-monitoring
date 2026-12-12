# Observability Rebuild & Deployment Plan (Fresh CT 127)

This runbook performs a **clean-slate rebuild** of your observability stack on a dedicated Proxmox LXC **CT 127 (`observability`, `10.128.53.11/24`)** using **VictoriaMetrics + VictoriaLogs + Grafana Alloy + Grafana (Provisioned as Code) + Uptime Kuma v2** — with **no config migration** from CT 125 and **direct copy-paste CLI commands** throughout.

---

## Phase 0 — Prerequisites (Before Creating CT 127)

### 1. Update Omada Firewall ACL Rule #8 (Required)
Because Omada **ACL Rule #11 (`DENY Untrusted to VLAN 42 Core`)** blocks VLAN 53 → VLAN 1 (`10.128.42.0/24`), CT 127 (`10.128.53.11`) cannot reach `pve-01`, `omada-oc200`, or `mcp-services` until it is added to **Rule #8 (`ALLOW Monitoring from DNS Network`)**:

1. Open Omada Controller (`https://10.128.42.2`).
2. Go to **Settings → Profiles → Groups** and open the IP Group used by **ACL Rule #8** (`69c769971898d20394f8cb12`, currently `10.128.53.10`).
3. Add **`10.128.53.11/32`** (`observability` CT 127) and save.
   * *(Optional)* Remove `10.128.53.10/32` once CT 125's old monitoring stack is removed.

### 2. Gather Credentials for `.env`
- **Docker Hub Username + Read-only PAT** (for `docker login dhi.io` to pull Docker Hardened Images)
- **Discord Webhook URL** (Discord channel *Integrations → Webhooks*)
- **SMTP Credentials** (host:port, user, app password, from/to email)
- **Omada Viewer Account + OpenAPI App** (read-only local user with 2FA disabled + Client Credentials OpenAPI app scoped to site `WHENHOF`)
- **Proxmox API Token** (`monitoring@pve!exporter` — created in Phase 2 below)

---

## Phase 1 — Dump Old Monitoring Stack on CT 125 (`infra-services`)

Clean wipe of old Grafana, Prometheus, Uptime Kuma, and logging containers on CT 125 (no config migration). Keeps **Nginx Proxy Manager (`npm`, `npm-db`)** untouched and frees ~600–800 MB RAM + stops the ~1.16 TB/day disk churn on `pve-01`.

Run on **`root@pve-01`**:
```bash
pct enter 125
```

Inside **CT 125 (`10.128.53.10`)**:
```bash
# 1. Inspect running containers & compose stacks first (confirm npm + npm-db names)
docker ps -a
docker compose ls

# 2. If the old monitoring stack was launched via a docker-compose file, tear it down:
#    cd /path/to/old-monitoring && docker compose down -v --remove-orphans

# 3. Stop and remove any standalone legacy monitoring containers
#    (Leaves npm, npm-db, and optionally node-exporter / cadvisor for CT 127 to scrape)
docker rm -fv \
  grafana \
  prometheus \
  uptime-kuma \
  loki \
  promtail \
  alertmanager \
  pve_exporter \
  pve-exporter \
  omada-exporter \
  omada_exporter \
  2>/dev/null || true

# 4. Reclaim unused Docker volumes, networks, and old images
docker volume prune -f
docker network prune -f
docker image prune -a -f

# 5. Verify only NPM (+ optional exporters) remain and disk space dropped
docker ps
df -h /
exit
```

---

## Phase 2 — Create CT 127 (`observability`) on `pve-01`

Run directly on **`root@pve-01`** (`10.128.42.10`):

### 1. Create the Unprivileged LXC + Separate Hot Data Disk (`mp0`, `backup=0`)
```bash
pct create 127 local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst \
  --hostname observability \
  --unprivileged 1 \
  --features nesting=1 \
  --cores 2 \
  --memory 2048 \
  --swap 512 \
  --net0 name=eth0,bridge=vmbr0,gw=10.128.53.1,ip=10.128.53.11/24,tag=53 \
  --nameserver "10.128.53.2 10.128.53.3" \
  --rootfs local-lvm:18 \
  --mp0 local-lvm:16,mp=/var/lib/observability,backup=0 \
  --onboot 1 \
  --startup order=2,up=30
```

### 2. Prepare ReadyNAS Folders & Attach Bind Mounts
```bash
# Verify ReadyNAS is mounted on pve-01 and create target subdirectories
mountpoint /mnt/pve/ReadyNAS
mkdir -p /mnt/pve/ReadyNAS/logs/archive /mnt/pve/ReadyNAS/backups/observability

# Grant CT 127's unprivileged root (container UID 0 -> host UID 100000) write access
# (If ReadyNAS enforces NFS root_squash and chown fails, fall back to chmod 777 on these two dirs)
chown -R 100000:100000 /mnt/pve/ReadyNAS/logs/archive /mnt/pve/ReadyNAS/backups/observability \
  || chmod -R 777 /mnt/pve/ReadyNAS/logs/archive /mnt/pve/ReadyNAS/backups/observability

# Attach ReadyNAS bind mounts to CT 127 (no custom lxc.idmap needed)
cat >> /etc/pve/lxc/127.conf <<'EOF'
lxc.mount.entry: /mnt/pve/ReadyNAS/logs mnt/nas-logs none bind,create=dir,rw 0 0
lxc.mount.entry: /mnt/pve/ReadyNAS/backups mnt/nas-backups none bind,create=dir,rw 0 0
EOF
```

### 3. Create Read-Only Proxmox API Token (Skip If Already Created)
```bash
pveum user add monitoring@pve --comment "Observability PVE Exporter (read-only)"
pveum aclmod / -user monitoring@pve -role PVEAuditor
pveum user token add monitoring@pve exporter --privsep=0
# Copy the printed token UUID for .env (PVE_TOKEN_VALUE)
```

### 4. Start CT 127 & Bootstrap Docker
```bash
pct start 127
pct enter 127
```

Inside **CT 127 (`10.128.53.11`)**:
```bash
# Install prerequisites + Docker Engine
apt-get update && apt-get install -y ca-certificates curl gnupg git sqlite3
curl -fsSL https://get.docker.com | sh

# Verify mounts: /var/lib/observability (16G local-lvm) + ReadyNAS bind mounts
df -h / /var/lib/observability /mnt/nas-logs /mnt/nas-backups

# Verify cross-VLAN reachability (validates Omada ACL Rule #8)
curl -skI https://10.128.42.10:8006 | head -n 1      # Proxmox pve-01
curl -skI https://10.128.42.2:443   | head -n 1      # Omada OC200
curl -sI  http://10.128.3.5:9100/metrics | head -n 1 # servarr-02
```

---

## Phase 3 — Deploy the Config-as-Code Stack on CT 127

Inside **CT 127 (`10.128.53.11`)**:

### 1. Copy / Clone Repo to `/opt/infra-monitoring`
Copy this repository onto CT 127 at `/opt/infra-monitoring` (via `git clone`, `scp`, or `rsync`), then prepare directories and permissions:

```bash
cd /opt/infra-monitoring

# Prepare hot data folders (mp0, backup=0) + local SQLite/dashboard folders (rootfs, backup=1)
mkdir -p \
  /var/lib/observability/victoriametrics \
  /var/lib/observability/victorialogs \
  /var/lib/observability/alloy \
  ./data/grafana \
  ./data/uptime-kuma \
  ./grafana/dashboards \
  ./victoriametrics/secrets

# Set non-root ownership for Docker Hardened Images (DHI) & readable config permissions
chown -R 65532:65532 ./data/grafana
chown -R 1000:1000 ./data/uptime-kuma
chown -R 473:473 /var/lib/observability/alloy
chmod -R a+rX ./grafana ./alloy
```

### 2. Authenticate to `dhi.io`, Configure `.env`, & Launch
```bash
# Authenticate to Docker Hardened Images registry (Docker Hub username + Read-only PAT)
docker login dhi.io

cp .env.example .env
chmod 600 .env
nano .env   # Fill Grafana password, Discord webhook, SMTP, Omada Viewer/OpenAPI, and PVE token

# Record host docker socket GID for non-root dhi.io/alloy:1
G=$(stat -c '%g' /var/run/docker.sock)
sed -i "s/^DOCKER_GID=.*/DOCKER_GID=$G/" .env

# Check no local service is occupying port 514 (UDP/TCP) or 9100
ss -lntup | grep -E ':(514|9100|3000|3001|8428|9428) ' || true

# Pull images and start stack
docker compose pull
docker compose up -d
docker compose ps
```

*(Optional: to also enable SNMP scraping for ReadyNAS/Omada switches, start with `docker compose --profile snmp up -d` and uncomment `snmp_infra` in `victoriametrics/scrape.yml`.)*

### 3. Schedule Nightly Config & SQLite Backups to ReadyNAS
```bash
chmod +x /opt/infra-monitoring/scripts/backup_configs.sh

# Test backup immediately
/opt/infra-monitoring/scripts/backup_configs.sh
ls -lh /mnt/nas-backups/observability/

# Add daily 02:30 cron job
(crontab -l 2>/dev/null; echo "30 2 * * * /opt/infra-monitoring/scripts/backup_configs.sh >/var/log/obs-backup.log 2>&1") | crontab -
```

---

## Phase 4 — Cut Over Syslog, Reverse Proxy & Uptime Kuma

1. **Omada Syslog (`https://10.128.42.2`):** Point Remote Syslog Server IP to **`10.128.53.11`**, Port **`514`** (UDP).
2. **ReadyNAS Syslog (`https://10.128.3.2/admin`, optional):** Point Remote Syslog to **`10.128.53.11:514`** (UDP).
3. **Nginx Proxy Manager (CT 125):** Point proxy hosts for Grafana (`:3000`) and Uptime Kuma (`:3001`) to **`10.128.53.11`**.
4. **Uptime Kuma (`http://10.128.53.11:3001`):**
   - Select **SQLite (Embedded)**, create admin account, configure **Discord** notification channel as default.
   - Add essential **HTTP(s) / TCP Port / DNS** monitors *(DHI omits `ping`)*: `DNS Primary` (`10.128.53.2`), `DNS Secondary` (`10.128.53.3`), `Grafana`, `Home Assistant`, `NPM` (`10.128.53.10`), `Omada OC200`, `Plex` (`/identity`), `PVE-01`, `ReadyNAS` (`TCP 2049` NFS), plus external WAN checks (`1.1.1.1:443`, `8.8.8.8:53`).
5. **Proxmox Nightly Backup Job:** Add CT `127` to your existing Proxmox daily/weekly `vzdump` schedule (only the tiny `8 GB` rootfs is backed up because `mp0` has `backup=0`).

---

## Phase 5 — Verification Checklist

```bash
# Quick CLI health check from CT 127
curl -s http://10.128.53.11:8428/targets | grep -E "proxmox|omada|node_exporter"
curl -s "http://10.128.53.11:9221/pve?target=10.128.42.10&cluster=1&node=1" | grep -E "^pve_up"
docker stats --no-stream
```

- [ ] **VictoriaMetrics Targets (`http://10.128.53.11:8428/targets`):** `proxmox`, `omada`, `node_exporter`, `cadvisor`, `victorialogs`, and `alloy` report `UP`.
- [ ] **VictoriaLogs (`http://10.128.53.11:9428/select/vmui`):** `job:omada` and `job:docker` return live logs.
- [ ] **Grafana (`http://10.128.53.11:3000`):** Both `VictoriaMetrics` and `VictoriaLogs` datasources test green under *Connections → Data sources*.
- [ ] **Grafana Alerts (`Alerting → Contact points`):** Test notifications succeed for both `discord-alerts` and `email-alerts`.
- [ ] **Memory Footprint:** Total CT 127 RSS sits around **~440–780 MB**, and `pve-01` host RAM remains comfortably under 80%.

---

## Phase 6 — Standardize Monitoring Agents Across All Docker LXCs

Once CT 127 is running and verified, standardize every Docker LXC (`110`, `111`, `121`, `125`, `126`) on the same lightweight monitoring agent layout:
- **Host metrics (`:9100`):** `prometheus-node-exporter` via APT (~15 MB RAM)
- **Container metrics (`:8081`):** Lean `cAdvisor` in `/opt/monitoring-agent/docker-compose.yml` (30s housekeeping + disabled high-cardinality metrics to save RAM/CPU on your 8 GB NUC)
- **Container logs (optional):** Lightweight `grafana/alloy` shipping Docker logs directly to VictoriaLogs on `10.128.53.11:9428`

### Run on Each Docker LXC (`110`, `111`, `121`, `125`, `126`)

```bash
# 1. Standardize host metrics via APT (skip if already installed)
apt-get update && apt-get install -y prometheus-node-exporter
systemctl enable --now prometheus-node-exporter

# 2. Replace any legacy standalone cadvisor container with the standardized stack
docker rm -f cadvisor 2>/dev/null || true
mkdir -p /opt/monitoring-agent

cat > /opt/monitoring-agent/docker-compose.yml <<'EOF'
x-logging: &default-logging
  driver: "json-file"
  options:
    max-size: "10m"
    max-file: "3"

services:
  cadvisor:
    image: ghcr.io/google/cadvisor:latest
    container_name: cadvisor
    restart: unless-stopped
    mem_limit: 128m
    logging: *default-logging
    command:
      - "--docker_only=true"
      - "--housekeeping_interval=30s"
      - "--disable_metrics=advtcp,cpu_topology,cpuset,hugetlb,memory_numa,process,referenced_memory,resctrl,sched,tcp,udp"
    volumes:
      - /:/rootfs:ro
      - /var/run:/var/run:ro
      - /sys:/sys:ro
      - /var/lib/docker/:/var/lib/docker:ro
      - /dev/disk/:/dev/disk:ro
    ports:
      - "8081:8080"
EOF

cd /opt/monitoring-agent && docker compose up -d
```

### Enable CT 126 (`mcp-services`) in VictoriaMetrics After Installing
Once `node_exporter` + `cadvisor` are running on `10.128.42.15`, uncomment the `mcp-services` targets in `/opt/infra-monitoring/victoriametrics/scrape.yml` on CT 127 and reload:
```bash
curl -X POST http://10.128.53.11:8428/-/reload
```

---

## Optional Follow-Up Housekeeping (Separate Maintenance Window)
- **Align legacy LXC subnet masks to `/24`:** CTs `110`, `111`, `125` still have `/27` in Proxmox (and CT `121` has `/29`), while all Omada networks are `/24`.
- **Retire offline `WDMyCloud` storage** in Proxmox if no longer in use.
