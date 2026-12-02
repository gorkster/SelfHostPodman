#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="${HOME}/SelfHostPodman"
QUADLET_DIR="${HOME}/.config/containers/systemd"

echo "=== Installing Quadlet Units and Initializing Directories ==="

# 1. Create persistent container data directories
echo "[1/4] Ensuring persistent volume directories exist..."
mkdir -p "${BASE_DIR}/caddy/data"
mkdir -p "${BASE_DIR}/caddy/config"
mkdir -p "${BASE_DIR}/pihole/etc-pihole"
mkdir -p "${BASE_DIR}/pihole/etc-dnsmasq.d"
mkdir -p "${BASE_DIR}/homeassistant/config"
mkdir -p "${BASE_DIR}/homepage/config"

# Arr stack persistent directories
mkdir -p "${BASE_DIR}/gluetun/data"
mkdir -p "${BASE_DIR}/qbittorrent/config"
mkdir -p "${BASE_DIR}/prowlarr/config"
mkdir -p "${BASE_DIR}/radarr/config"
mkdir -p "${BASE_DIR}/sonarr/config"
mkdir -p "${BASE_DIR}/bazarr/config"
mkdir -p "${BASE_DIR}/seerr/config"

# Garmin Grafana stack persistent directories
mkdir -p "${BASE_DIR}/garmin/influxdb"
mkdir -p "${BASE_DIR}/garmin/grafana"
mkdir -p "${BASE_DIR}/garmin/tokens"
mkdir -p "${BASE_DIR}/garmin/fit_filestore"

# Media data directory structure (TRaSH Guides hardlink compliant)
mkdir -p "${BASE_DIR}/data/torrents/movies"
mkdir -p "${BASE_DIR}/data/torrents/tv"
mkdir -p "${BASE_DIR}/data/media/movies"
mkdir -p "${BASE_DIR}/data/media/tv"
chmod -R 775 "${BASE_DIR}/data"

# Initialize Home Assistant configuration if missing
mkdir -p "${BASE_DIR}/homeassistant/config/.storage"
if [ ! -f "${BASE_DIR}/homeassistant/config/configuration.yaml" ]; then
    echo "Creating initial configuration.yaml for Home Assistant..."
    cp "${BASE_DIR}/homeassistant/configuration.yaml.example" "${BASE_DIR}/homeassistant/config/configuration.yaml"
fi
if [ ! -f "${BASE_DIR}/homeassistant/config/.storage/http" ]; then
    echo "Pre-seeding Home Assistant reverse proxy storage config..."
    cp "${BASE_DIR}/homeassistant/storage-http.json.example" "${BASE_DIR}/homeassistant/config/.storage/http"
fi

# Initialize Gluetun env file if missing
if [ ! -f "${BASE_DIR}/gluetun/gluetun.env" ]; then
    echo "Creating initial gluetun.env template..."
    cp "${BASE_DIR}/gluetun/gluetun.env.example" "${BASE_DIR}/gluetun/gluetun.env"
    echo "NOTE: Edit ${BASE_DIR}/gluetun/gluetun.env with your VPN provider credentials!"
fi

# Initialize Homepage env file if missing
if [ ! -f "${BASE_DIR}/homepage/homepage.env" ]; then
    echo "Creating initial homepage.env template..."
    cp "${BASE_DIR}/homepage/homepage.env.example" "${BASE_DIR}/homepage/homepage.env"
fi

# Initialize Garmin Grafana env files if missing
if [ ! -f "${BASE_DIR}/garmin/garmin.env" ]; then
    echo "Creating initial garmin.env template..."
    cp "${BASE_DIR}/garmin/garmin.env.example" "${BASE_DIR}/garmin/garmin.env"
fi
if [ ! -f "${BASE_DIR}/garmin/grafana.env" ]; then
    echo "Creating initial grafana.env template..."
    cp "${BASE_DIR}/garmin/grafana.env.example" "${BASE_DIR}/garmin/grafana.env"
fi

# 2. Ensure Quadlet directory exists
echo "[2/4] Ensuring Quadlet directory exists: ${QUADLET_DIR}"
mkdir -p "${QUADLET_DIR}"

# 3. Create symlinks for Quadlets
echo "[3/4] Linking Quadlet definitions..."
for f in "${BASE_DIR}"/systemd/*; do
    fname=$(basename "$f")
    # If Pi-hole is installed as a system Quadlet for DHCP, skip user link
    if [ "$fname" = "pihole.container" ] && [ -f "/etc/containers/systemd/pihole.container" ]; then
        echo "  Skipping pihole.container (managed as system Quadlet in /etc/containers/systemd)"
        rm -f "${QUADLET_DIR}/${fname}"
        continue
    fi
    target="${QUADLET_DIR}/${fname}"
    if [ -L "$target" ] || [ -f "$target" ]; then
        rm -f "$target"
    fi
    ln -s "$f" "$target"
    echo "  Linked $fname -> $target"
done

# 4. Reload systemd user daemon to let Quadlet generator create services
echo "[4/4] Reloading systemd user daemon..."
systemctl --user daemon-reload

echo ""
echo "=== Quadlets successfully installed! ==="
echo "The following systemd services are now generated:"
echo "  - Core: pihole.service, caddy.service, homeassistant.service, homepage.service"
echo "  - Network: proxy-network.service"
echo "  - Arr & VPN: gluetun.service, qbittorrent.service, prowlarr.service, radarr.service, sonarr.service, bazarr.service, seerr.service"
echo "  - Garmin Grafana: influxdb.service, garmin-fetch-data.service, grafana.service"
echo ""
echo "To start core services & dashboard:"
echo "  systemctl --user start proxy-network.service caddy homepage pihole homeassistant"
echo ""
echo "To start the arr stack:"
echo "  systemctl --user start gluetun qbittorrent prowlarr radarr sonarr bazarr seerr"
echo ""
echo "To start the Garmin Grafana stack:"
echo "  systemctl --user start influxdb garmin-fetch-data grafana"
echo ""
echo "To check status:"
echo "  systemctl --user status gluetun qbittorrent radarr sonarr prowlarr bazarr seerr influxdb garmin-fetch-data grafana"
