# Infra Monitoring & Observability Platform

Centralized metrics, logs, uptime monitoring, and alerting for the **WHENHOF** home lab and Proxmox VE (`pve-01`) infrastructure — deployed as **config-as-code** on dedicated LXC **`10.128.53.11/24`** (`observability`, Proxmox CT `127`, VLAN 53), using **Docker Hardened Images (`dhi.io`)** wherever available.

---

## Stack Summary

| Layer | Component | Port | Role |
| :--- | :--- | :---: | :--- |
| **Frontend & Alerting** | **Grafana** (`dhi.io/grafana:13`, provisioned as code) | `3000` | 7 provisioned dashboards, log exploration, Unified Alerting (**Discord + SMTP Email**) |
| **Metrics Backend** | **VictoriaMetrics** (single-node) | `8428` | Drop-in Prometheus replacement (`scrape.yml`, PromQL/MetricsQL, `90d` retention) |
| **Logs Backend** | **VictoriaLogs** | `9428` | Lightweight full-text log database (`60d` / `10 GiB` cap) + built-in `vmui` |
| **Log Collector** | **Grafana Alloy** (`dhi.io/alloy:1`) | `514` UDP/TCP, `12345` | Omada/Proxmox/NAS syslog receiver (`raw` mode for multi-line AP batches) + Docker logs → VictoriaLogs |
| **Uptime / Synthetics** | **Uptime Kuma v2** (`dhi.io/uptime-kuma:2`, SQLite) | `3001` | HTTP(s)/TCP/DNS essential service & dual-WAN availability checks + Discord alerts |
| **Exporters** | `pve-exporter`, `rcooler/omada_exporter` (Web + OpenAPI), `dhi.io/node-exporter`, `ghcr.io/google/cadvisor`, *(optional `snmp-exporter`)* | `9221`, `9202`, `9100`, `8081`, `9116` | Proxmox API, Omada OC200 v6 API, Linux host, Docker, and SNMP metrics |

---

## Architecture Overview

```mermaid
flowchart TD
    subgraph Network["Omada SDN (VLAN 1 — 10.128.42.0/24)"]
        GW["WHENHOFER7206 Gateway<br/>10.128.42.1"]
        OC["omada-oc200 Controller<br/>10.128.42.2"]
        SW1["WHENHOFSG2210MP Switch<br/>10.128.42.4"]
        SW2["WHENHOFSG2008P Switch<br/>10.128.42.5"]
        AP["WHENHOFEAP670 AP<br/>10.128.42.8"]
    end

    subgraph Proxmox["Proxmox Host pve-01 (10.128.42.10/24 — NUC i5 / 8 GB RAM)"]
        PVE["PVE 9.2 API (:8006)<br/>& Node Exporter (:9100)"]
        GUESTS["LXCs & VM<br/>core-infra-01/02 · infra-services (NPM)<br/>servarr-02 · plex-lxc · haos-vm · mcp-services"]
    end

    subgraph Obs["CT 127: observability (10.128.53.11/24 — VLAN 53)"]
        Alloy["Grafana Alloy<br/>Syslog 514 UDP/TCP (RFC3164)"]
        OmadaExp["Omada Exporter :9202"]
        PveExp["PVE Exporter :9221"]
        LocalExp["Node Exporter :9100<br/>& cAdvisor :8081"]
        VL["VictoriaLogs :9428<br/>(60d / 10 GiB cap)"]
        VM["VictoriaMetrics :8428<br/>(90d retention)"]
        Grafana["Grafana :3000<br/>(Provisioned Dashboards & Alerts)"]
        Kuma["Uptime Kuma v2 :3001"]
    end

    subgraph Storage["Storage Tiers"]
        HOT[("CT 127 mp0: local-lvm 16 GB<br/>/var/lib/observability (backup=0)")]
        NAS[("ReadyNAS 314 (10.128.3.2)<br/>/data/logs & /data/backups/observability")]
    end

    subgraph Alerts["Alert Channels"]
        DISCORD["Discord Webhook<br/>(Warning + Critical)"]
        EMAIL["SMTP Email<br/>(Critical)"]
    end

    GW -->|Syslog UDP 514| Alloy
    OC -->|Syslog UDP 514| Alloy
    SW1 -->|Syslog UDP 514| Alloy
    SW2 -->|Syslog UDP 514| Alloy
    AP -->|Syslog UDP 514| Alloy

    OC -->|HTTPS API 30s| OmadaExp
    PVE -->|PVE API 30s| PveExp
    PVE -->|Node Metrics| VM
    GUESTS -->|Node & cAdvisor| VM

    OmadaExp --> VM
    PveExp --> VM
    LocalExp --> VM
    Alloy --> VL

    VM --- HOT
    VL --- HOT
    Grafana -.->|Daily config & SQLite backup| NAS
    Kuma -.->|Daily config & SQLite backup| NAS

    VM --> Grafana
    VL --> Grafana
    Grafana --> DISCORD
    Grafana --> EMAIL
    Kuma --> DISCORD
    Kuma --> EMAIL
```

---

## Pre-Flight Checklist (Do Not Skip)

1. **Docker Hardened Images (`dhi.io`):** Run `docker login dhi.io` (Docker Hub username + Read-only PAT) before pulling `dhi.io/grafana:13`, `dhi.io/alloy:1`, `dhi.io/node-exporter:1-alpine`, and `dhi.io/uptime-kuma:2`.
2. **Omada ACL Rule #8 (`ALLOW Monitoring from DNS Network`):** Ensure **`10.128.53.11/32`** is in source IP Group (`69c769971898d20394f8cb12`) in Omada Controller so Rule #11 doesn't block CT 127 from reaching `pve-01`, `omada-oc200`, and `mcp-services`.
3. **All Omada networks are `/24`:** CT 127 uses `10.128.53.11/24`. (Legacy `/27` and `/29` masks on CTs 110, 111, 121, 125 are documented in [docs/architecture.md](docs/architecture.md).)
4. **Fresh rebuild runbook:** Follow the step-by-step copy-paste CLI commands in [docs/migration-plan.md](docs/migration-plan.md) to stand up CT 127 cleanly.

---

## Documentation Index

- **[Step-by-Step Rebuild & Deployment Plan](docs/migration-plan.md)** — Copy-paste CLI commands for Omada ACL Rule #8, CT 125 wipe, CT 127 creation (`pct create`), Docker setup, stack launch, cutover, and verification
- **[Architecture, Audited Networks, ACLs & Memory Budget](docs/architecture.md)** — Hardware audit, `/24` VLAN map, Omada firewall matrix, and container RAM limits
- **[Storage & ReadyNAS Backup Guide](docs/nas-storage-guide.md)** — Hot `local-lvm` (`mp0`, `backup=0`) vs. ReadyNAS `/data/logs` & `/data/backups/observability/`
- **[Proxmox VE & Host Monitoring Setup](docs/proxmox-monitoring-setup.md)** — PVE API token, `node_exporter`, Home Assistant scraping, and Grafana dashboards
- **[Omada SDN Syslog & VictoriaLogs Setup](docs/omada-syslog-setup.md)** — Controller syslog config, `omada-exporter` viewer account, and LogsQL queries
