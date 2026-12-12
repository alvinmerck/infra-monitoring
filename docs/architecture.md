# Central Monitoring Architecture & Audited Environment

This document captures the audited hardware, `/24` Omada network topology, firewall ACL rules, Proxmox guest inventory, memory budget, and storage design for the **WHENHOF** observability platform on **CT 127 (`observability`, `10.128.53.11/24`)**.

---

## 1. Audited Proxmox Host (`pve-01`)

| Property | Audited Value |
| :--- | :--- |
| **Hostname / IP** | `pve-01` — `10.128.42.10/24` (VLAN 1 Management, bridge `vmbr0`) |
| **Proxmox Version** | Proxmox VE `9.2.32` (Kernel `7.0.14-30-pve`) |
| **CPU** | Intel Core i5-8259U @ 2.30 GHz (4 cores / 8 threads) |
| **Memory** | **8 GB RAM** (`7.62 GiB`) — *tight budget; `vm.swappiness=10` configured and strict container `mem_limit` caps enforced* |
| **Local Storage (256 GB SSD)** | `local`: 64.0 GiB (~47 GiB free) · `local-lvm`: 130.1 GiB (~40 GiB free) |
| **NAS Storage (ReadyNAS 314)** | `ReadyNAS`: NFS v4.1 `10.128.3.2:/data/core` at `/mnt/pve/ReadyNAS` — **10.90 TiB total** (~3.46 TiB free) |
| **Secondary Storage** | `WDMyCloud`: CIFS `10.128.20.47/Public` — *currently offline/inactive* |

---

## 2. Audited Omada LAN Networks (All `/24`)

Verified directly against Omada Controller (`omada-oc200` @ `10.128.42.2`, site `WHENHOF`):

| VLAN | Network Name | Gateway / Subnet | DHCP | Primary DNS |
| :---: | :--- | :--- | :---: | :--- |
| **1** | Management (Default) | `10.128.42.1/24` | Enabled (`.3–.254`) | Auto |
| **2** | Secure Network | `10.128.2.1/24` | Enabled (`.21–.254`) | `10.128.53.2`, `.3` |
| **3** | NAS Network | `10.128.3.1/24` | Enabled (`.21–.254`) | `10.128.53.2`, `.3` |
| **20** | IoT Network | `10.128.20.1/24` | Enabled (`.10–.254`) | `10.128.53.2`, `.3` |
| **53** | DNS Network | `10.128.53.1/24` | **Disabled (static)** | — |
| **100** | Guest Network | `10.128.100.1/24` | Enabled (`.2–.254`) | `10.128.53.2`, `.3` |
| **200** | Camera Network | `10.128.200.1/24` | Enabled (`.2–.254`) | `10.128.53.2`, `.3` |

> **Subnet Mask Drift Note:** All 7 Omada networks are `/24`, while legacy Proxmox LXC configs for `core-infra-01` (`10.128.53.2/27`), `core-infra-02` (`10.128.53.3/27`), `infra-services` (`10.128.53.10/27`), and `servarr-02` (`10.128.3.5/29`) still use older `/27` and `/29` masks. New **CT 127** uses **`10.128.53.11/24`** to match Omada cleanly.

---

## 3. Audited Omada Gateway Firewall ACLs (`WHENHOFER7206`)

| Index | Rule Name | Action | Direction / Scope | Impact on CT 127 (`10.128.53.11`, VLAN 53) |
| :---: | :--- | :---: | :--- | :--- |
| **6** | `ALLOW Secure Network to All` | ALLOW | VLAN 2 → All VLANs (All) | Workstations on VLAN 2 can reach Grafana (`:3000`) and Kuma (`:3001`) on CT 127 |
| **7** | `ALLOW DNS Services` | ALLOW | All other VLANs → VLAN 53 (TCP/UDP) | **Inbound syslog (UDP/TCP 514)** from Omada (VLAN 1), Proxmox (VLAN 1), ReadyNAS (VLAN 3), and IoT (VLAN 20) to CT 127 is already allowed |
| **8** | `ALLOW Monitoring from DNS Network` | ALLOW | IP Group `69c769971898d20394f8cb12` → VLANs 1, 3, 20, 200 (TCP/UDP/ICMP) | Includes `10.128.53.11/32` so CT 127 scrapes `pve-01` (`.42.10`), `omada-oc200` (`.42.2`), switches/AP, and `mcp-services` (`.42.15`) |
| **10** | `ALLOW VLAN 53 CORE INFRA to VLAN 3 NAS` | ALLOW | VLAN 53 → VLAN 3 & VLAN 20 (TCP/UDP) | CT 127 can already reach ReadyNAS (`.3.2`), `servarr-02` (`.3.5`), `plex-lxc` (`.20.4`), and `haos-vm` (`.20.6`) |
| **11** | `DENY Untrusted to VLAN 42 Core` | DENY | VLANs 100, 20, 200, 3, **53** → VLAN 1 & VLAN 2 | Blocks CT 127 → VLAN 1 unless covered by Rule #8 above; blocks CT 127 → VLAN 2 (`mc-01` is monitored via `pve-exporter` instead) |

---

## 4. Audited Proxmox Guest Inventory

| VMID | Type | Hostname | IP / Configured CIDR | VLAN | vCPU | RAM | Disk | Monitoring Method |
| :---: | :--- | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **110** | LXC (Debian) | `core-infra-01` | `10.128.53.2/27` | 53 | 2 | 1 GB | 4 GB | `pve-exporter` + `node_exporter` (:9100) + `cAdvisor` (:8081) |
| **111** | LXC (Debian) | `core-infra-02` | `10.128.53.3/27` | 53 | 2 | 1 GB | 4 GB | `pve-exporter` + `node_exporter` (:9100) + `cAdvisor` (:8081) |
| **121** | LXC (Debian) | `servarr-02` | `10.128.3.5/29` | 3 | 4 | 4 GB | 20 GB | `pve-exporter` + `node_exporter` (:9100) + `cAdvisor` (:8081) |
| **125** | LXC (Debian) | `infra-services` | `10.128.53.10/27` | 53 | 4 | 4 GB | 20 GB | NPM host (after cleanup); `pve-exporter` + `node_exporter` + `cAdvisor` |
| **126** | LXC (Debian) | `mcp-services` | `10.128.42.15/24` | 1 | 1 | 1 GB | 8 GB | `pve-exporter` (+ optional `node_exporter` / `cAdvisor`) |
| **127** | LXC (Debian) | `observability` | **`10.128.53.11/24`** | 53 | 2 | 2 GB | 18G + 16G `mp0` | **Dedicated Observability Host** |
| **130** | LXC (Debian) | `plex-lxc` | `10.128.20.4/24` | 20 | 4 | 4 GB | 12 GB | `pve-exporter` + `node_exporter` (:9100) |
| **140** | VM (HAOS) | `haos-vm` | `10.128.20.6/24` | 20 | 2 | 2.5 GB (1.5G balloon) | 32 GB | `pve-exporter` (+ optional HA `/api/prometheus` :8123) |
| **150** | LXC (Debian) | `mc-01` | `10.128.2.10/24` | 2 | 4 | 4 GB | 10 GB | `pve-exporter` only *(VLAN 2 isolated by ACL Rule #11)* |

---

## 5. Three-Tier Storage Strategy

Why we no longer put active TSDB/log writes directly over NFS (and why we separate them from `rootfs`):

| Tier | Backing Storage | Path in CT 127 | `vzdump`? | Payload |
| :--- | :--- | :--- | :---: | :--- |
| **Tier 1: Configs & SQLite** | `local-lvm` (`rootfs`, 18 GB) | `/opt/infra-monitoring/` | **Yes (`backup=1`)** | OS, Docker images, Compose, provisioning YAML, Grafana & Uptime Kuma SQLite DBs |
| **Tier 2: Hot TSDB & Logs** | `local-lvm` (`mp0`, 16 GB) | `/var/lib/observability/` | **No (`backup=0`)** | VictoriaMetrics TSDB (`90d`), VictoriaLogs (`60d` / `10 GiB` cap), Alloy positions/WAL — fast local SSD I/O, zero NFS locking issues, zero nightly `vzdump` bloat |
| **Tier 3: Cold / Backups** | ReadyNAS 314 (`10.128.3.2`) | `/mnt/nas-logs/` & `/mnt/nas-backups/` | **No** | Daily config + SQLite backups (`/data/backups/observability/`, 14-day retention) & optional cold log archives (`/data/logs/archive/`) |

---

## 6. Memory Budget (8 GB NUC Protection)

Replacing Prometheus + Loki + Promtail with **VictoriaMetrics + VictoriaLogs + Grafana Alloy** cuts typical RSS roughly in half while keeping hard ceilings on every container:

| Service | `mem_limit` | Typical RSS | Role |
| :--- | :---: | :---: | :--- |
| `victoriametrics` | `384m` | ~60–140 MB | Metrics TSDB + scraper + `vmui` |
| `victorialogs` | `256m` | ~40–100 MB | Full-text log store + `vmui` |
| `grafana` | `384m` | ~100–160 MB | Dashboards + Unified Alerting (Discord + SMTP) |
| `uptime-kuma` | `256m` | ~90–140 MB | Service availability & status page (v2) |
| `alloy` | `192m` | ~50–80 MB | RFC 3164 syslog receiver + Docker logs |
| `cadvisor` | `128m` | ~40–65 MB | CT 127 Docker container metrics |
| `omada-exporter` | `96m` | ~20–35 MB | Omada OC200 API scraper |
| `pve-exporter` | `96m` | ~25–40 MB | Proxmox VE API scraper |
| `node-exporter` | `64m` | ~15–20 MB | CT 127 host metrics |
| **Total Ceiling** | **~1.86 GB** | **~440–780 MB** | Fits comfortably inside CT 127's 2 GB allocation |
