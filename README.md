# Self-Hosted Podman Quadlets on Fedora 44 Server

A rootless, systemd-managed infrastructure using **Podman Quadlets** for:
- **Pi-hole**: DNS sinkhole, ad blocker, and **LAN DHCP server** (migrated from bare-metal)
- **Home Assistant**: Smart home automation platform
- **Caddy**: Modern reverse proxy with automatic HTTPS and WebSocket support
- **Homepage**: Unified, modern application portal and live monitoring dashboard
- **Gluetun**: High-performance VPN client with built-in killswitch
- **qBittorrent**: Torrent download client strictly routed through Gluetun VPN
- **Arr Stack & Discovery**: **Prowlarr**, **Radarr**, **Sonarr**, **Bazarr**, and **Seerr**
- **Garmin Grafana**: Garmin Connect data fetcher (`garmin-fetch-data`), **InfluxDB 1.11** time-series database, and **Grafana** dashboards

---

## 1. Hardware & System Context

- **Host**: Lenovo ThinkCentre M720q (Tiny PC)
- **CPU**: Intel Core i5-8500T (6 cores / 6 threads, 35W TDP, Intel UHD 630 with QuickSync)
- **RAM**: 8 GB DDR4
- **OS**: Fedora 44 Server (SELinux enabled, systemd init, firewalld)

### Total Estimated Resource Usage
| Category | Services | RAM Footprint | CPU Usage |
| :--- | :--- | :--- | :--- |
| **Core Infrastructure** | Caddy, Pi-hole (DNS+DHCP), Home Assistant, Fedora OS | ~1.2 – 1.5 GB | ~3 – 5% |
| **Download & VPN** | Gluetun VPN, qBittorrent | ~200 – 350 MB | ~1 – 3% |
| **Arr Media Stack** | Prowlarr, Radarr, Sonarr, Bazarr | ~550 – 800 MB | ~1 – 3% |
| **Total All Services** | **All 9 Services Running** | **~2.0 – 2.7 GB** | **~5 – 10%** |
| **Remaining Headroom** | Available for Linux cache / Jellyfin | **~5.3 – 6.0 GB free** | **~90% idle** |

---

## 2. Network & Architecture Diagram

```
                       Physical LAN Clients
                                │
        ┌───────────────────────┼────────────────────────┐
        │                       │                        │
  Port 67 (DHCP)           Port 53 (DNS)          Ports 80/443 (HTTP/S)
  (Broadcasts)                  │                        │
        │                       │                        ▼
        ▼                       ▼             ┌─────────────────────┐
 ┌────────────────────────────────────┐       │   caddy container   │
 │          pihole container          │       │   (proxy.network)   │
 │           (Network=host)           │       └──────────┬──────────┘
 └─────────────────┬──────────────────┘                  │
                   │                                     │
           Web Admin (8080)                              │
                   ▲                                     │
                   └─────────── host.containers.internal ┤
                               (Reverse Proxy Routing)   ├────── host.containers.internal:8123 ─────> ┌─────────────────────┐
                                                         │                                             │    homeassistant    │
                                                         │                                             │   (Network=host)    │
                                                         │                                             └─────────────────────┘
                                                         │
                                                         ├────── Internal Podman Bridge (`proxy.network`) ──────┐
                                                         │                                                      │
                                                         ▼                                                      ▼
                                              ┌─────────────────────┐                                ┌─────────────────────┐
                                              │  gluetun container  │                                │   arr containers    │
                                              │   (VPN Tunnel)      │                                │  (radarr, sonarr,   │
                                              └──────────┬──────────┘                                │   prowlarr, bazarr) │
                                                         │ Network=container:gluetun                 └─────────────────────┘
                                                         ▼
                                              ┌─────────────────────┐
                                              │ qbittorrent client  │
                                              │ (Killswitch active) │
                                              └─────────────────────┘
```

---

## 3. Remote Storage Configuration (NAS / File Server)

To support instant **hardlinks** (instant imports without copying files or duplicating disk space), media and downloads use a unified folder structure:

```
/mnt/nas/data/ (or ~/SelfHostPodman/data/)
├── torrents/
│   ├── movies/
│   └── tv/
└── media/
    ├── movies/
    └── tv/
```

### 1. Mount NFS on Fedora Host
Add to your `/etc/fstab` (replace with your NAS IP and export path):
```text
192.168.1.100:/volume1/data  /mnt/nas/data  nfs  defaults,nofail,noatime,_netdev  0 0
```
Mount it:
```bash
sudo mkdir -p /mnt/nas/data
sudo mount /mnt/nas/data
```

### 2. Configure Fedora SELinux for Network Mounts
```bash
# Allow rootless Podman containers to access NFS mounts:
sudo setsebool -P virt_use_nfs 1

# If using SMB/CIFS instead:
sudo setsebool -P virt_use_samba 1
```

### 3. Point Quadlets to your Mount
By default, the Quadlet units mount `%h/SelfHostPodman/data:/data:z`.
If you mounted your NAS to `/mnt/nas/data`, you can either:
* Symlink it: `ln -s /mnt/nas/data ~/SelfHostPodman/data`
* Or edit the `Volume=` line in `systemd/{qbittorrent,radarr,sonarr,bazarr}.container` to `/mnt/nas/data:/data:z`.

---

## 4. Reverse Proxy URLs & Internal Connections

### Caddy Reverse Proxy Domains (via `Caddyfile`)
| Service | Domain | Target |
| :--- | :--- | :--- |
| **Homepage Portal** | `https://home.lab.gorkster.net` | `homepage:3000` |
| **Pi-hole Web** | `https://pihole.lab.gorkster.net` | `host.containers.internal:8080` |
| **Home Assistant** | `https://ha.lab.gorkster.net` | `host.containers.internal:8123` |
| **qBittorrent** | `https://qbit.lab.gorkster.net` | `gluetun:8085` |
| **Prowlarr** | `https://prowlarr.lab.gorkster.net` | `prowlarr:9696` |
| **Radarr** | `https://radarr.lab.gorkster.net` | `radarr:7878` |
| **Sonarr** | `https://sonarr.lab.gorkster.net` | `sonarr:8989` |
| **Bazarr** | `https://bazarr.lab.gorkster.net` | `bazarr:6767` |
| **Seerr** | `https://seer.lab.gorkster.net` | `seerr:5055` |
| **Garmin Grafana** | `https://garmin.lab.gorkster.net` | `grafana:3000` |

### Inter-Service Communication within `proxy.network`
When linking services together in their respective web UIs:
* **Add qBittorrent to Prowlarr/Radarr/Sonarr**:
  * Host: `gluetun`
  * Port: `8085`
* **Add Prowlarr to Radarr/Sonarr**:
  * Host: `prowlarr`
  * Port: `9696`
* **Add Radarr / Sonarr to Bazarr**:
  * Host: `radarr` (Port `7878`) / `sonarr` (Port `8989`)
* **Add Radarr / Sonarr to Seerr**:
  * Host: `radarr` (Port `7878`) / `sonarr` (Port `8989`)

---

## 5. Quick Start & Installation

### Step 1: Run Host Setup
```bash
~/SelfHostPodman/scripts/01-setup-host.sh
```

### Step 2: Configure VPN in Gluetun
Copy and edit the VPN configuration:
```bash
cp ~/SelfHostPodman/gluetun/gluetun.env.example ~/SelfHostPodman/gluetun/gluetun.env
nano ~/SelfHostPodman/gluetun/gluetun.env
```
*(Add your Wireguard private key or OpenVPN credentials from your VPN provider).*

### Step 3: Install Quadlets
```bash
# Install user-level Quadlets (Caddy, Home Assistant, Homepage, Arr apps)
~/SelfHostPodman/scripts/03-install-quadlets.sh

# Install Pi-hole as a system Quadlet (Required for DHCP ARP-cache injection)
sudo cp ~/SelfHostPodman/systemd/pihole.container /etc/containers/systemd/pihole.container
sudo sed -i "s|%h|${HOME}|g" /etc/containers/systemd/pihole.container
sudo systemctl daemon-reload
sudo systemctl enable --now pihole.service
```

### Step 4: Start Services
```bash
# Start user network and core services
systemctl --user start proxy-network.service caddy.service homepage.service homeassistant.service

# Start VPN and Arr stack
systemctl --user start gluetun.service qbittorrent.service prowlarr.service radarr.service sonarr.service bazarr.service seerr.service

# Start Garmin Grafana stack
systemctl --user start influxdb.service garmin-fetch-data.service grafana.service
```

### Step 5: Check Status & Logs
```bash
# Status
systemctl --user status gluetun qbittorrent radarr sonarr prowlarr influxdb garmin-fetch-data grafana

# Live logs
journalctl --user -u gluetun -f
journalctl --user -u qbittorrent -f
journalctl --user -u garmin-fetch-data -f
```

---

## 6. Garmin Grafana Migration & Operations

All three Garmin Grafana services (`influxdb`, `garmin-fetch-data`, `grafana`) run as rootless Podman Quadlets on `proxy.network`, with Caddy routing `https://garmin.lab.gorkster.net` to `grafana:3000` (and localhost fallback on `127.0.0.1:3001`, since Homepage uses `127.0.0.1:3000`).

### 1. Migrate Existing InfluxDB Database & Tokens from Docker VM
Use `scripts/04-migrate-garmin.sh` to export your InfluxDB 1.11 database (`GarminStats`) and Garmin Connect OAuth tokens from your Docker Compose VM and restore them on `rutabega`:

1. **On the local Docker VM**, export the database and OAuth tokens:
   ```bash
   # Copy scripts/04-migrate-garmin.sh to the VM (or run it directly if the repo is accessible)
   ./04-migrate-garmin.sh backup ./garmin-migration-backup.tar.gz

   # Transfer the archive to rutabega
   scp ./garmin-migration-backup.tar.gz agortmaker@rutabega.lab.gorkster.net:~/
   ```
   *(If your Docker containers use non-default names or your `garminconnect-tokens` directory is on the host, pass `INFLUX_CONTAINER=...`, `FETCH_CONTAINER=...`, or `GARMIN_DIR=/path/to/garmin-grafana`.)*

2. **On `rutabega`**, install the Quadlets (if not done already) and restore the backup:
   ```bash
   ~/SelfHostPodman/scripts/03-install-quadlets.sh
   ~/SelfHostPodman/scripts/04-migrate-garmin.sh restore ~/garmin-migration-backup.tar.gz
   ```
   The restore script copies your OAuth tokens to `~/SelfHostPodman/garmin/tokens/`, ensures `influxdb.service` is running, restores `GarminStats`, verifies the measurements, and starts `garmin-fetch-data.service` and `grafana.service`.

3. Restart or reload Caddy so it picks up the new `garmin.lab.gorkster.net` route:
   ```bash
   systemctl --user reload-or-restart caddy.service
   ```

### 2. Fresh Garmin Connect Login / Token Refresh
If you do not migrate existing OAuth tokens (or when tokens expire after ~1 year and MFA/2FA is enabled), run an interactive one-off container to generate tokens in `~/SelfHostPodman/garmin/tokens`:
```bash
systemctl --user stop garmin-fetch-data.service
systemctl --user start influxdb.service

podman run --rm -it \
  --network=proxy \
  --userns=keep-id:uid=1000,gid=1000 \
  --env-file="$HOME/SelfHostPodman/garmin/garmin.env" \
  -v "$HOME/SelfHostPodman/garmin/tokens:/home/appuser/.garminconnect:U,Z" \
  docker.io/thisisarpanghosh/garmin-fetch-data:latest

systemctl --user start garmin-fetch-data.service
```

### 3. Historical Data Backfill
To backfill older Garmin Connect dates into InfluxDB on `rutabega`:
```bash
systemctl --user stop garmin-fetch-data.service

podman run --rm \
  --network=proxy \
  --userns=keep-id:uid=1000,gid=1000 \
  --env-file="$HOME/SelfHostPodman/garmin/garmin.env" \
  -e MANUAL_START_DATE=YYYY-MM-DD \
  -e MANUAL_END_DATE=YYYY-MM-DD \
  -v "$HOME/SelfHostPodman/garmin/tokens:/home/appuser/.garminconnect:U,Z" \
  docker.io/thisisarpanghosh/garmin-fetch-data:latest

systemctl --user start garmin-fetch-data.service
```
