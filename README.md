# Infra Monitoring & Observability Platform

Centralized metrics and log analytics for home lab infrastructure across the **WHENHOF** network.

---

## Architecture Overview

```mermaid
flowchart TD
    subgraph Network Devices [VLAN 1 & VLAN 42 Core]
        GW[ER7206 Gateway<br>10.128.42.1]
        OC[OC200 Controller<br>10.128.42.2]
        SW1[SG2210MP Switch<br>10.128.42.4]
        SW2[SG2008P Switch<br>10.128.42.5]
        AP[EAP670 AP<br>10.128.42.8]
    end

    subgraph Infra Services [10.128.53.10 / VLAN 53]
        Promtail[Promtail<br>Syslog Port 514 UDP/TCP]
        Exporter[Omada Prometheus Exporter<br>API Scraper]
        NodeExp[Node Exporter<br>Host Metrics]
        Loki[Grafana Loki<br>Log Engine]
        Prom[Prometheus<br>Metrics TSDB]
        Grafana[Grafana Dashboard<br>Port 3000]
    end

    subgraph Storage [ReadyNAS / VLAN 3]
        NAS[(ReadyNAS 10TB<br>NFS Share /mnt/nas-monitoring)]
    end

    GW -->|Syslog UDP 514| Promtail
    OC -->|Syslog UDP 514| Promtail
    SW1 -->|Syslog UDP 514| Promtail
    SW2 -->|Syslog UDP 514| Promtail
    AP -->|Syslog UDP 514| Promtail

    OC -->|Open API 15s| Exporter
    Exporter --> Prom
    NodeExp --> Prom
    Promtail --> Loki

    Loki -->|Historical Chunks| NAS
    Prom -->|Long-term TSDB Blocks| NAS

    Loki --> Grafana
    Prom --> Grafana
```

---

## Tiered Storage Strategy (NUC SSD vs ReadyNAS 10TB)

| Data Tier | Storage Target | Path | Purpose |
| :--- | :--- | :--- | :--- |
| **Hot Metadata / Fast Cache** | NUC SSD (`10.128.53.10`) | `/opt/monitoring/data/` | Grafana SQLite db, active Prometheus WAL buffer (~2-5 GB max) |
| **Bulk Historical Archive** | ReadyNAS (10TB) | `/mnt/nas-monitoring/` | Prometheus TSDB cold blocks (1+ year retention) and Loki syslog chunks |

*Gateway ACL Rule #10 (`ALLOW VLAN 53 CORE INFRA to VLAN 3 NAS`) explicitly allows NFS (TCP/UDP 111, 2049) traffic from `10.128.53.10` to ReadyNAS.*

---

## Quick Start Deployment

### 1. Configure the ReadyNAS NFS Share
Follow the [ReadyNAS Storage Guide](docs/nas-storage-guide.md) to export a share (e.g. `/data/monitoring`) with read/write access allowed for `10.128.53.10`.

### 2. Prepare the Host (`10.128.53.10`)
Clone this repository to `/opt/infra-monitoring`:
```bash
git clone <repo-url> /opt/infra-monitoring
cd /opt/infra-monitoring
```

### 3. Mount ReadyNAS Storage
```bash
chmod +x scripts/*.sh
sudo ./scripts/setup_nfs_mount.sh --nas-ip 10.128.3.X --nas-share /data/monitoring
```

### 4. Configure Environment
```bash
cp .env.example .env
nano .env
```
Provide your Omada controller credentials and Grafana admin password.

### 5. Launch Stack
```bash
sudo ./scripts/deploy.sh
```
Access Grafana at `http://10.128.53.10:3000` (or proxy via Nginx Proxy Manager).

---

## Documentation Index
- [Architecture & Data Flow](docs/architecture.md)
- [ReadyNAS NFS Configuration](docs/nas-storage-guide.md)
- [Omada Syslog Configuration](docs/omada-syslog-setup.md)
