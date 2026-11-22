# Project Context: Infra Monitoring

Centralized observability and log intelligence platform deployed on `10.128.53.10` (`infra-services`, PCT 125).

## Host & Network Context
- **Deployment Host**: `10.128.53.10` (Proxmox Container / Ubuntu)
- **Host Role**: Core Infra / Nginx Proxy Manager / Monitoring
- **VLAN**: 53 (`10.128.53.0/24` - DNS & Core Infra)
- **Controller Host**: `10.128.42.2` (OC200, Management VLAN 1)
- **Gateway**: `10.128.42.1` (TL-ER7206)
- **NAS Backend**: ReadyNAS on VLAN 3 (`10.128.3.0/24`) with 10TB capacity

## Storage Rules
- Never store long-term Prometheus TSDB blocks or raw Loki log chunks on the local NUC root disk (`/dev/mapper/pve-root` / 256GB SSD).
- All bulk time-series data and log chunks must be stored in `/mnt/nas-monitoring/` (ReadyNAS NFS mount).
- Only store lightweight hot caches and configs locally under `/opt/infra-monitoring/data/`.

## Service Ports
- **Grafana**: `3000`
- **Prometheus**: `9090`
- **Loki**: `3100`
- **Promtail Syslog Receiver**: `514` (UDP and TCP)
- **Omada Exporter**: `9202`
- **Node Exporter**: `9100`
