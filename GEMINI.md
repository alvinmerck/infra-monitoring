# Project Context: Infra Monitoring

Centralized observability, alerting, and log intelligence platform deployed on **`10.128.53.11/24`** (`observability`, Proxmox CT `127`, VLAN 53), replacing the legacy Prometheus/Grafana/Uptime Kuma stack on CT `125` (`infra-services`).

> **Read-Only Reference Rule**: Never modify, rename, or delete any files under `/old-infra`. It is a read-only archive of legacy configurations.

## Host & Network Context
- **Proxmox Host**: `pve-01` (`10.128.42.10/24`, Management VLAN 1)
  - **Hardware**: Intel NUC — Core i5-8259U (4c/8t), **8 GB RAM** (`7.62 GiB` — tight memory budget; keep all monitoring containers memory-capped; `vm.swappiness=10` configured), 256 GB SSD (`local` 64 GiB + `local-lvm` 130 GiB)
  - **Version**: Proxmox VE `9.2.32` (Kernel `7.0.14-30-pve`)
- **Deployment Host**: `10.128.53.11/24` (`observability`, **Unprivileged Debian 13 LXC CT 127**, 2 vCPU, 2 GB RAM, 18 GB `rootfs` + 16 GB `mp0`, `nesting=1`)
- **VLAN**: 53 (`10.128.53.0/24` — DNS Network; **all 7 Omada LANs are `/24`**)
- **Controller Host**: `10.128.42.2` (`omada-oc200`, Management VLAN 1)
- **Gateway**: `10.128.42.1` (`WHENHOFER7206` / TL-ER7206)
- **NAS Backend**: ReadyNAS 314 (`storage-01`, `10.128.3.2/24`, VLAN 3) — 10.90 TiB capacity (~3.5 TiB free), mounted on `pve-01` via NFS v4.1 (`10.128.3.2:/data/core` -> `/mnt/pve/ReadyNAS`)

## Audited Proxmox Guest Inventory (`pve-01`)
| ID | Type | Name | IP / Configured CIDR | VLAN | Status | Notes |
| :--- | :--- | :--- | :--- | :---: | :--- | :--- |
| `110` | LXC (Debian) | `core-infra-01` | `10.128.53.2/27`* | 53 | running | Primary DNS + Tailscale |
| `111` | LXC (Debian) | `core-infra-02` | `10.128.53.3/27`* | 53 | running | Secondary DNS + Tailscale |
| `121` | LXC (Debian) | `servarr-02` | `10.128.3.5/29`* | 3 | running | Media stack; bind-mounts `/mnt/pve/ReadyNAS/media` |
| `125` | LXC (Debian) | `infra-services` | `10.128.53.10/27`* | 53 | running | Nginx Proxy Manager (`npm` + `npm-db`) after legacy monitoring cleanup |
| `126` | LXC (Debian) | `mcp-services` | `10.128.42.15/24` | 1 | running | Docker MCP servers (`proxmox`, `omada`, `nas` ro) |
| `127` | LXC (Debian) | `observability` | `10.128.53.11/24` | 53 | running | **Dedicated Observability Stack** (DHI Grafana/Alloy/Kuma/Node Exporter, VictoriaMetrics, VictoriaLogs) |
| `130` | LXC (Debian) | `plex-lxc` | `10.128.20.4/24` | 20 | running | Plex w/ Intel iGPU + `/mnt/pve/ReadyNAS/media` |
| `140` | VM (HAOS) | `haos-vm` | `10.128.20.6/24` | 20 | running | Home Assistant OS (QEMU Guest Agent enabled; `2560 MB` RAM / `1536 MB` balloon) |
| `150` | LXC (Debian) | `mc-01` | `10.128.2.10/24` | 2 | stopped (on-demand) | Game server (VLAN 2; monitored via `pve-exporter`) |

*\*Note: All Omada networks are `/24`; LXCs 110, 111, 121, and 125 still carry legacy `/27` or `/29` masks in Proxmox and can be aligned to `/24` during maintenance.*

## Critical Firewall Requirement (Omada ACL Rule #8)
- **Rule #8 (`ALLOW Monitoring from DNS Network`)** uses IP Group `69c769971898d20394f8cb12` (includes `10.128.53.11/32` for CT 127).
- **Rule #11 (`DENY Untrusted to VLAN 42 Core`)** blocks VLAN 53 -> VLAN 1 (`10.128.42.0/24`) and VLAN 2 (`10.128.2.0/24`).

## Storage Rules
- **Tier 1 (`rootfs`, `local-lvm` 18 GB, `backup=1`)**: OS, Docker, `/opt/infra-monitoring/` configs, Grafana & Uptime Kuma SQLite DBs (backed up nightly by `vzdump` + `scripts/backup_configs.sh`).
- **Tier 2 (`mp0`, `local-lvm` 16 GB, `backup=0`)**: Mounted at `/var/lib/observability` for hot VictoriaMetrics TSDB (`90d`), VictoriaLogs (`60d` / `10 GiB` cap), and Alloy state. Kept on local SSD for fast I/O without NFS locking issues, and **excluded from `vzdump`**.
- **Tier 3 (ReadyNAS bind mounts)**: `/mnt/pve/ReadyNAS/logs` -> `/mnt/nas-logs` (cold log archives) and `/mnt/pve/ReadyNAS/backups` -> `/mnt/nas-backups` (automated daily config & SQLite backups in `/data/backups/observability/`).

## Service Ports (CT 127 — `10.128.53.11`)
- **Grafana (Frontend + Unified Alerting)**: `3000`
- **Uptime Kuma v2**: `3001`
- **VictoriaMetrics (Metrics TSDB + `vmui`)**: `8428`
- **VictoriaLogs (Logs Store + `vmui`)**: `9428`
- **Grafana Alloy (Syslog Receiver + UI)**: `514` (UDP/TCP -> container `1514`), `12345` (HTTP UI)
- **Omada Exporter**: `9202`
- **Proxmox VE Exporter**: `9221`
- **Node Exporter**: `9100`
- **cAdvisor**: `8081`
- **SNMP Exporter (optional `--profile snmp`)**: `9116`
