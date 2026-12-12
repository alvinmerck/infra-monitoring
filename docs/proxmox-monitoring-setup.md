# Proxmox VE & Host Monitoring Setup Guide

This guide covers monitoring **`pve-01`** (`10.128.42.10/24`), all Proxmox guests, storage pools, and supporting hosts from **CT 127 (`observability`, `10.128.53.11/24`)**.

---

## 1. Key Findings from the Live Proxmox & Omada Audit

1. **8 GB RAM Budget on `pve-01`:**
   * `pve-01` (Intel Core i5-8259U, 8 GB RAM / `7.62 GiB`) runs ~5.6 GiB RAM used before CT 125 cleanup.
   * **Fix:** Switching from Prometheus + Loki to **VictoriaMetrics + VictoriaLogs** (~440–780 MB typical RSS total) + strict `mem_limit` caps + provisioned `ProxmoxHostMemoryPressure` and `HostHighSwapUsage` alerts.
2. **Legacy CT 125 Disk Churn & Nightly `vzdump` Bloat:**
   * Old monitoring on CT 125 was churning ~1.16 TB/day of disk reads and bloating daily `vzdump` backups to ~4 GB compressed.
   * **Fix:** Dedicated CT 127 with a separate `16 GB` `mp0` disk (`backup=0`) on `local-lvm` for hot TSDB/logs, keeping `rootfs` (`8 GB`, `backup=1`) tiny.
3. **Omada Subnet Masks & ACLs:**
   * All 7 Omada networks are `/24` (`10.128.53.0/24` for VLAN 53). CT 127 uses `10.128.53.11/24`.
   * **Required:** Add `10.128.53.11` to Omada **ACL Rule #8 (`ALLOW Monitoring from DNS Network`)** IP Group (`69c769971898d20394f8cb12`).
   * **VLAN 2 Isolation (`mc-01`, `10.128.2.10`):** Blocked from VLAN 53 by ACL Rule #11; safely monitored via `pve-exporter` without poking holes into VLAN 2.
4. **Offline `WDMyCloud` Storage:**
   * `WDMyCloud` (`10.128.20.47/Public`, CIFS) is currently offline in Proxmox. Disable/remove it in Proxmox if retired.

---

## 2. Create the Read-Only Proxmox API Token (`pve-exporter`)

Run once on **`root@pve-01:~#`** (`10.128.42.10`) if not already created:

```bash
# 1. Create a dedicated read-only user
pveum user add monitoring@pve --comment "Observability PVE Exporter (read-only)"

# 2. Assign built-in PVEAuditor (read-only) role
pveum aclmod / -user monitoring@pve -role PVEAuditor

# 3. Create API token without privilege separation (inherits PVEAuditor)
pveum user token add monitoring@pve exporter --privsep=0
```

Paste the printed **`value`** UUID into `/opt/infra-monitoring/.env` on CT 127 (`10.128.53.11`):
```dotenv
PVE_USER=monitoring@pve
PVE_TOKEN_NAME=exporter
PVE_TOKEN_VALUE=<paste-uuid-here>
PVE_VERIFY_SSL=false
```

### Verify `pve-exporter` After Deployment
```bash
curl -s "http://10.128.53.11:9221/pve?target=10.128.42.10&cluster=1&node=1" | grep -E "^pve_up"
```

---

## 3. Target Host Exporters (`node_exporter` :9100 & `cAdvisor` :8081)

`victoriametrics/scrape.yml` scrapes `node_exporter` on port `9100` for:
- `observability` (CT 127, local container `node-exporter:9100`)
- `pve-01` (`10.128.42.10:9100`)
- `core-infra-01` (`10.128.53.2:9100`) & `core-infra-02` (`10.128.53.3:9100`)
- `infra-services` (`10.128.53.10:9100`)
- `servarr-02` (`10.128.3.5:9100`)
- `plex-lxc` (`10.128.20.4:9100`)
- *(Optional)* `mcp-services` (`10.128.42.15:9100`)

### Install `node_exporter` on Debian Hosts / LXCs (If Missing)
```bash
apt-get update && apt-get install -y prometheus-node-exporter
systemctl enable --now prometheus-node-exporter
curl -s http://localhost:9100/metrics | head -n 5
```

### Hot-Reload VictoriaMetrics After Editing `victoriametrics/scrape.yml`
```bash
curl -X POST http://10.128.53.11:8428/-/reload
```

---

## 4. Optional: Enable Home Assistant (`haos-vm` @ `10.128.20.6`) Scraping

1. Add `prometheus:` to Home Assistant's `configuration.yaml` and restart HA.
2. Create a Long-Lived Access Token in Home Assistant (**Profile → Security → Long-Lived Access Tokens**).
3. On CT 127 (`10.128.53.11`), save it to the gitignored secrets directory:
   ```bash
   printf '%s' 'YOUR_HA_LONG_LIVED_TOKEN' > /opt/infra-monitoring/victoriametrics/secrets/hass_token
   chmod 600 /opt/infra-monitoring/victoriametrics/secrets/hass_token
   ```
4. Uncomment the `homeassistant` job in `victoriametrics/scrape.yml` and reload VictoriaMetrics (`curl -X POST http://10.128.53.11:8428/-/reload`).

---

## 5. Provisioned Grafana Dashboards (`grafana/dashboards/`)

All 7 dashboards are provisioned as code in `grafana/dashboards/` and auto-loaded into Grafana's **Infrastructure** folder:

| Dashboard File | Source / ID | Covers |
| :--- | :---: | :--- |
| `10347.json` | Grafana.com `10347` | `pve-01` CPU/RAM/swap, all VMs/LXCs, and storage pools |
| `10229.json` | Grafana.com `10229` | VictoriaMetrics ingestion rate, memory, disk usage, and scrape health |
| `1860.json` | Grafana.com `1860` | Detailed Linux CPU, RAM, swap, disk I/O, and NIC metrics per host |
| `14282.json` | Grafana.com `14282` | Per-container CPU, memory, and network stats across Docker hosts |
| `omada-rcooler.json` | `RCooLeR/omada_exporter` | Full Omada overview: WAN/ISP, devices, clients, site alerts, controller health |
| `omada-dev.json` | `RCooLeR/omada_exporter` | Per-device drilldown (`WHENHOFER7206`, switches, `EAP670`), ports, PoE, radios |
| `omada-gateway-firewall.json` | Custom (VM + VL) | ER7206 WAN health, SYN Attack Defense drops, Wi-Fi `src→dst` flows, live OC200/ER7206 logs |
