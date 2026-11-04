#!/usr/bin/env bash
set -euo pipefail

echo "=== Step 1: Configuring Host Prerequisites for Rootless Podman Quadlets ==="

# 1. Enable User Lingering
# This ensures that user systemd services (and Podman Quadlets) start automatically on boot
# and continue running when the user logs out.
echo "[1/4] Enabling systemd user lingering for user: $USER"
loginctl enable-linger "$USER"

# 2. Configure unprivileged port binding
# By default, rootless users cannot bind to ports below 1024.
# Pi-hole needs:
#   - Port 53 (DNS udp/tcp)
#   - Port 67 (DHCP server udp broadcast)
# Caddy reverse proxy needs:
#   - Port 80 (HTTP)
#   - Port 443 (HTTPS/QUIC)
echo "[2/4] Setting sysctl net.ipv4.ip_unprivileged_port_start=53 (requires sudo)"
sudo tee /etc/sysctl.d/99-podman-rootless-ports.conf > /dev/null << 'EOF'
# Allow rootless podman containers to bind to low ports (53 for DNS, 67 for DHCP, 80/443 for HTTP/S)
net.ipv4.ip_unprivileged_port_start=53
EOF
sudo sysctl --system > /dev/null

# 3. Firewalld configuration (Fedora default)
echo "[3/4] Opening necessary ports in firewalld (requires sudo)"
sudo firewall-cmd --permanent --add-service=dns      # Port 53 udp/tcp
sudo firewall-cmd --permanent --add-service=dhcp     # Port 67 udp
sudo firewall-cmd --permanent --add-service=http     # Port 80 tcp
sudo firewall-cmd --permanent --add-service=https    # Port 443 tcp/udp
# Home Assistant direct web fallback (optional):
sudo firewall-cmd --permanent --add-port=8123/tcp
sudo firewall-cmd --reload

# 4. Check and configure systemd-resolved to free port 53 for Pi-hole
echo "[4/4] Freeing port 53 from systemd-resolved stub listener..."
if ss -tulpn | grep -qE '127.0.0.5[34]:53'; then
    echo "Disabling systemd-resolved DNSStubListener..."
    sudo mkdir -p /etc/systemd/resolved.conf.d
    echo -e "[Resolve]\nDNSStubListener=no" | sudo tee /etc/systemd/resolved.conf.d/disable-stub.conf > /dev/null
    sudo ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
    sudo systemctl restart systemd-resolved
    echo "Port 53 successfully freed for Pi-hole!"
else
    echo "Port 53 is already free."
fi

echo "=== Host configuration complete! ==="
