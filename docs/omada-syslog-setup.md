# Omada SDN Controller Syslog Configuration Guide

Follow these steps to configure your TP-Link Omada SDN Controller (`10.128.42.2`) to stream all router attacks, WAN status, device disconnects, and client events to your new self-hosted Promtail syslog collector on `10.128.53.10`.

---

## 1. Controller Web UI Configuration

1. Open your browser and navigate to the Omada Controller:
   `https://10.128.42.2:8043` (or `https://10.128.42.2/`).
2. Log in with your administrator account.
3. Depending on your Omada Controller version:
   * **Global Settings** (bottom-left gear icon in Global View) → **Syslog** (or **Maintenance**).
   * OR at the site level: **Settings** → **Controller Settings** → **Export to Syslog Server**.
4. Configure the remote syslog parameters:
   * **Enable Remote Syslog**: Toggle to **ON / Checked**.
   * **Syslog Server IP**: `10.128.53.10`
   * **Port**: `514`
   * **Protocol**: `UDP` (or `TCP` if supported by your firmware).
   * **Facility**: `Local0` (default).
   * **Log Levels**: Check **Information**, **Warning**, and **Error**.
5. Click **Apply / Save**.

---

## 2. Verification

Once saved, the ER7206 gateway, SG2210MP/SG2008P switches, and EAP670 AP will stream syslog packets directly to `10.128.53.10:514`.

### Test on `10.128.53.10`:
Check Promtail container logs to verify incoming messages:
```bash
docker logs -f promtail
```
You should see incoming Omada events tagged with `job="omada"`.

In Grafana:
1. Navigate to **Explore**.
2. Select the **Loki** data source.
3. Query:
   ```logql
   {job="omada"}
   ```
4. Filter by security events:
   ```logql
   {job="omada"} |= "Detected TCP SYN packets attack"
   ```
