#!/usr/bin/env bash

echo "Turning on firewall..."
read -rp "What should be allowed through the firewall? (e.g. ssh, 80/tcp, 21/tcp): " permitted
sudo ufw default deny incoming
sudo ufw default allow outgoing

# Split on commas and/or spaces into an array
IFS=', ' read -ra rules <<< "$permitted"

if [[ ${#rules[@]} -eq 0 ]]; then
    echo "No rules entered; only defaults applied."
else
    for rule in "${rules[@]}"; do
        echo "Allowing: $rule"
        sudo ufw allow "$rule" || echo "  Failed to add rule: $rule"
    done
fi

sudo ufw logging on
sudo ufw --force enable
sudo ufw status verbose

echo "Securing kernel settings..."
KERNEL_CONF=/etc/sysctl.d/99-team.conf

KERNEL_SETTINGS=(
    "net.ipv4.tcp_syncookies = 1"
    "net.ipv4.ip_forward = 0"
    "net.ipv4.conf.all.rp_filter = 1"
    "net.ipv4.conf.default.rp_filter = 1"
    "net.ipv4.conf.all.accept_redirects = 0"
    "net.ipv4.conf.all.send_redirects = 0"
    "net.ipv4.conf.all.accept_source_route = 0"
    "net.ipv4.icmp_echo_ignore_broadcasts = 1"
    "net.ipv4.conf.all.log_martians = 1"
    "net.ipv6.conf.all.accept_redirects = 0"
    "kernel.randomize_va_space = 2"
    "fs.protected_symlinks = 1"
    "fs.protected_hardlinks = 1"
    "fs.suid_dumpable = 0"
    "kernel.dmesg_restrict = 1"
    "net.ipv4.tcp_rfc1337 = 1"
)

echo "[*] Writing $KERNEL_CONF..."
printf '%s\n' "${KERNEL_SETTINGS[@]}" | sudo tee "$KERNEL_CONF" > /dev/null
sudo sysctl -p /etc/sysctl.d/99-team.conf
sudo sysctl -w net.ipv4.tcp_rfc1337=1


