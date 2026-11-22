# Central Monitoring Architecture & Data Flow

This document outlines the design and storage mechanics of the centralized observability platform for the **WHENHOF** infrastructure.

---

## 1. Network Placement

* **Host**: `10.128.53.10` (`infra-services` / Proxmox CT 125)
* **Subnet / VLAN**: VLAN 53 (`10.128.53.0/24` - Core Infrastructure)
* **Firewall Access**:
  * **VLAN 53 to VLAN 3 (ReadyNAS)**: Authorized by Gateway ACL Rule #10 (`ALLOW VLAN 53 CORE INFRA to VLAN 3 NAS`).
  * **VLAN 53 to VLAN 1 (Omada Controller)**: Authorized by Gateway ACL Rule #8 (`ALLOW Monitoring from DNS Network`).
  * **All VLANs to VLAN 53 (Syslog Ingestion)**: Syslog traffic on UDP `514` flows from ER7206, switches, and APs to `10.128.53.10`.

---

## 2. Storage Tiering (NUC SSD vs 10TB ReadyNAS)

### The Problem
The Proxmox host is a compact Intel NUC equipped with a 256GB SSD. Storing raw syslog, high-frequency metrics, and multiple retention snapshots would rapidly consume root partition space and cause Proxmox I/O lockups.

### The Solution: Hybrid Tiering
1. **Tier 1: Hot Cache (Local SSD)**
   * **Path**: `/opt/infra-monitoring/data/`
   * **Payload**: Grafana SQLite database, plugin binaries, active transaction journals (~2–5 GB total).
   * **Why**: High IOPS, ultra-low latency for UI responsiveness.

2. **Tier 2: Cold Archive (ReadyNAS 10TB NFS)**
   * **Path**: `/mnt/nas-monitoring/`
   * **Payload**:
     * `/mnt/nas-monitoring/prometheus`: Historical 2-hour TSDB block chunks, WAL compaction (365-day retention).
     * `/mnt/nas-monitoring/loki`: Indexed syslog chunks and table archives (90-day retention).
   * **Why**: Terabytes of capacity, fault-tolerant RAID on ReadyNAS, immune to NUC disk constraints.

---

## 3. Data Ingestion Pipeline

```mermaid
sequenceDiagram
    participant OM as Omada Gateway / Switches
    participant PT as Promtail (Port 514 UDP)
    participant LK as Loki (Port 3100)
    participant GF as Grafana (Port 3000)

    OM->>PT: RFC 5424 Syslog: "Detected TCP SYN packets attack and dropped 21493 packets"
    Note over PT: Pipeline Regex: matches "Detected TCP SYN packets attack"<br/>Extracts dropped_packets: 21493<br/>Adds label: event_type="syn_attack"
    PT->>LK: Push structured chunk over HTTP /loki/api/v1/push
    LK->>LK: Write chunk to ReadyNAS NFS (/mnt/nas-monitoring/loki)
    GF->>LK: LogQL Query: sum_over_time({event_type="syn_attack"}[5m])
    LK-->>GF: Real-time attack volume data stream
```
