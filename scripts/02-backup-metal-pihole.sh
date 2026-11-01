#!/usr/bin/env bash
set -euo pipefail

BACKUP_DIR="${HOME}/SelfHostPodman/backups/metal-pihole-$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR"

echo "=== Pi-hole Bare Metal Backup Script ==="
echo "Backing up existing metal configuration to: $BACKUP_DIR"

# 1. Teleporter export via pihole CLI if available
if command -v pihole >/dev/null 2>&1; then
    echo "Creating Teleporter archive using 'pihole -a -t'..."
    cd "$BACKUP_DIR"
    sudo pihole -a -t || true
fi

# 2. Raw copy of /etc/pihole and /etc/dnsmasq.d
if [ -d "/etc/pihole" ]; then
    echo "Copying /etc/pihole..."
    sudo cp -rp /etc/pihole "$BACKUP_DIR/etc-pihole"
fi

if [ -d "/etc/dnsmasq.d" ]; then
    echo "Copying /etc/dnsmasq.d..."
    sudo cp -rp /etc/dnsmasq.d "$BACKUP_DIR/etc-dnsmasq.d"
fi

# Fix ownership so user can inspect and access
sudo chown -R "$USER:$USER" "$BACKUP_DIR"

echo "Backup completed successfully! Files saved in:"
ls -lh "$BACKUP_DIR"

echo ""
echo "=== Steps to disable bare-metal Pi-hole before starting container ==="
echo "Run the following commands to free up port 53 and web ports:"
echo "  sudo systemctl stop pihole-FTL"
echo "  sudo systemctl disable pihole-FTL"
echo "  # If lighttpd or another web server was installed with Pi-hole:"
echo "  sudo systemctl stop lighttpd 2>/dev/null || true"
echo "  sudo systemctl disable lighttpd 2>/dev/null || true"
