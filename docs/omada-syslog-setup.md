# Omada SDN Syslog & VictoriaLogs Configuration Guide

Follow these steps to stream TP-Link Omada SDN Controller (`omada-oc200` @ `10.128.42.2`) events — gateway attacks, WAN status, switch/AP disconnects, and DHCP leases — to **Grafana Alloy** on **`10.128.53.11`** (`observability`, CT 127), stored in **VictoriaLogs**.

---

## 1. Audited Omada SDN Devices (Site: `WHENHOF`)

| Device Name | Model | IP (VLAN 1 — `/24`) | Role |
| :--- | :--- | :--- | :--- |
| `WHENHOFER7206` | TL-ER7206 v1.0 | `10.128.42.1` | Core Gateway / Firewall |
| `omada-oc200` | OC200 Controller | `10.128.42.2` | SDN Controller |
| `WHENHOFSG2210MP` | TL-SG2210MP v1.0 | `10.128.42.4` | Core PoE Switch |
| `WHENHOFSG2008P` | SG2008P v3.20 | `10.128.42.5` | Access PoE Switch |
| `WHENHOFEAP670` | EAP670(EU) v1.0 | `10.128.42.8` | Wi-Fi 6 Access Point |

---

## 2. Firewall Prerequisite (ACL Rule #8)

- **Inbound Syslog (`VLAN 1 → 10.128.53.11:514`):** Already permitted by **ACL Rule #7 (`ALLOW DNS Services`)** (allows TCP & UDP from all VLANs to VLAN 53).
- **Outbound Metrics Scraping (`10.128.53.11 → 10.128.42.2:443`):** Requires adding **`10.128.53.11/32`** to the source IP Group (`69c769971898d20394f8cb12`) of **ACL Rule #8 (`ALLOW Monitoring from DNS Network`)** in Omada Controller → **Settings → Profiles → Groups**.

---

## 3. Controller Web UI Syslog Configuration

1. Open Omada Controller: `https://10.128.42.2/` (or `:8043`).
2. Navigate to **Site View (`WHENHOF`) → Settings → Services → Export Data / Syslog** (or **Global View → Settings → System Settings → Syslog**).
3. Configure remote syslog:
   * **Enable Remote Logging / Syslog**: **ON**
   * **Server IP**: **`10.128.53.11`** *(updated from old `10.128.53.10`)*
   * **Port**: `514`
   * **Protocol**: `UDP` | **Format**: **`RFC 3164`**
   * **Log Levels**: **Information**, **Warning**, and **Error**
4. Click **Apply / Save**.

> **Note:** Omada EAP670 APs batch multi-line kernel client-flow logs (with trailing `\u0000` padding) into oversized UDP packets. `alloy/config.alloy` runs with `syslog_format = "raw"` (requiring `--stability.level=experimental` on Alloy), drops empty/`\u0000` lines via `stage.drop`, and enriches Omada SYN attacks, device disconnects/reconnects, WAN down events, and DHCP leases with an `event_type` label.

---

## 4. Create Omada Viewer Account & OpenAPI App (`rcooler/omada_exporter`)

Omada Controller v6 (`6.4.x`) uses `rcooler/omada_exporter:latest` (a maintained fork of `charlie-haley/omada_exporter` with v6 + OpenAPI support):

1. **Local Viewer User (Web API metrics):** In Omada Controller → **Global View → Settings → Admins**, create a local user (`monitoring_viewer`) with **Viewer** (read-only) permissions scoped to site **`WHENHOF`** and **2FA disabled** (interactive 2FA blocks Web API login with `-30182`).
2. **OpenAPI App (WAN, ISP, VPN & Client metrics):** In Omada Controller → **Global View → Settings → Platform Integration → Open API**, click **Add New App** in **Client Mode** (Viewer role scoped to `WHENHOF`) and copy the **Client ID** and **Client Secret**.
3. Set `OMADA_USER`, `OMADA_PASS`, `OMADA_CLIENT_ID`, and `OMADA_SECRET_ID` in `/opt/infra-monitoring/.env` on CT 127 (`OMADA_HOST=https://10.128.42.2:443`, `OMADA_SITE=WHENHOF`).

---

## 5. Verification & VictoriaLogs Queries (LogsQL)

### Check Alloy & Omada Exporter on CT 127 (`10.128.53.11`):
```bash
docker logs --tail 50 alloy
curl -s http://10.128.53.11:9202/metrics | head -n 20
```

### Query in Grafana (`http://10.128.53.11:3000` → **Explore → VictoriaLogs**) or `http://10.128.53.11:9428/select/vmui`:
```logsql
# All Omada syslog events
job:omada

# WAN / TCP SYN flood attack drops
job:omada AND event_type:syn_attack

# Gateway, switch, or AP disconnect / WAN down events
job:omada AND event_type:in(device_disconnect, wan_down)

# DHCP lease allocations
job:omada AND event_type:dhcp_lease

# All OC200 / ER7206 controller & gateway logs (excludes EAP670 flow stream)
job:omada AND source_ip:10.128.42.2

# Top Wi-Fi source -> destination flows (EAP670)
job:omada AND "IP SRC=" | extract "IP SRC=<src_ip> IP DST=<dst_ip> IP proto=<proto>" | stats by (src_ip, dst_ip, proto) count() as hits | sort by (hits desc) | limit 20

# Full-text search for a specific IP or MAC across all logs
job:omada AND "10.128.20."

# Local Docker container errors on CT 127
job:docker AND (error OR warn OR fail)
```

---

## 6. Optional: Forward Proxmox (`pve-01`) & ReadyNAS Syslog to CT 127

* **ReadyNAS (`https://10.128.3.2/admin`):** *System → Settings → Alerts / Syslog* → Remote Syslog `10.128.53.11:514` (UDP).
* **Proxmox (`10.128.42.10`):** If `rsyslog` is installed:
  ```bash
  echo '*.* @@10.128.53.11:514' > /etc/rsyslog.d/90-observability-forward.conf
  systemctl restart rsyslog
  ```
