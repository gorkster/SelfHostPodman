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

# 4. Check systemd-resolved conflict on port 53
echo "[4/4] Checking systemd-resolved port 53 status..."
if ss -tulpn | grep -q '127.0.0.53:53'; then
    echo "NOTICE: systemd-resolved is active on 127.0.0.53:53."
    echo "If Pi-hole is bound to 0.0.0.0:53, it may conflict on Fedora."
    echo "To disable the stub listener, set 'DNSStubListener=no' in /etc/systemd/resolved.conf"
    echo "and restart systemd-resolved: sudo systemctl restart systemd-resolved"
fi

echo "=== Host configuration complete! ==="
