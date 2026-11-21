#!/usr/bin/env bash

echo "Beginning script for initial hardening of the Linux Mint desktop."
read -rp "Please enter all users, including admins (NO commas, use spaces): " -a users
read -rp "Please enter all admins (NO commas, use spaces): " -a admins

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

echo "Securing Password Settings..."
PASS_DEFS=/etc/login.defs
sudo cp "$PASS_DEFS" "$PASS_DEFS.bak"

declare -A PASS_POLICY=(
    [PASS_MAX_DAYS]=90
    [PASS_MIN_DAYS]=1
    [PASS_WARN_AGE]=7
)

for key in "${!PASS_POLICY[@]}"; do
    val=${PASS_POLICY[$key]}
    if sudo grep -qE "^[[:space:]]*${key}[[:space:]]" "$PASS_DEFS"; then
        sudo sed -i -E "s/^[[:space:]]*${key}[[:space:]].*/${key}\t${val}/" "$PASS_DEFS"
    else
        echo -e "${key}\t${val}" | sudo tee -a "$PASS_DEFS" > /dev/null
    fi
done

echo "[*] Current values:"
grep -E "^(PASS_MAX_DAYS|PASS_MIN_DAYS|PASS_WARN_AGE)" "$PASS_DEFS"

for user in "${users[@]}"; do
    sudo chage -M 90 -m 1 -W 7 "$user"        # replace with your command
done

sudo apt install -y libpam-pwquality

# Backups first: a broken PAM file can lock you out
for f in /etc/security/pwquality.conf /etc/pam.d/common-password /etc/pam.d/common-auth; do
    sudo cp "$f" "$f.bak"
done

PWQ=/etc/security/pwquality.conf
PWQ_SETTINGS=(
    "minlen = 12"
    "ucredit = -1"
    "lcredit = -1"
    "dcredit = -1"
    "ocredit = -1"
    "dictcheck = 1"
    "usercheck = 1"
    "enforce_for_root"
)
for entry in "${PWQ_SETTINGS[@]}"; do
    key=$(echo "${entry%%=*}" | xargs)
    if sudo grep -qE "^[[:space:]]*${key}\b" "$PWQ"; then
        sudo sed -i -E "s/^[[:space:]]*${key}\b.*/${entry}/" "$PWQ"
    else
        echo "$entry" | sudo tee -a "$PWQ" > /dev/null
    fi
done

# Confirm pam_pwquality is active
if grep -q pam_pwquality /etc/pam.d/common-password; then
    echo "[*] pam_pwquality is enabled in common-password"
else
    echo "[!] pam_pwquality NOT found in common-password"
fi

CP=/etc/pam.d/common-password
for opt in remember=5 minlen=12; do
    k=${opt%%=*}
    if sudo grep -qE "^password.*pam_unix\.so.*\b${k}=" "$CP"; then
        sudo sed -i -E "/^password.*pam_unix\.so/ s/\b${k}=[0-9]+/${opt}/" "$CP"
    else
        sudo sed -i -E "/^password.*pam_unix\.so/ s/$/ ${opt}/" "$CP"
    fi
done

sudo sed -i -E '/pam_unix\.so/ s/[[:space:]]+nullok(_secure)?\b//g' /etc/pam.d/common-auth

echo "[*] pwquality.conf:"
grep -vE '^\s*(#|$)' "$PWQ"
echo "[*] common-password pam_unix line:"
grep pam_unix "$CP"
echo "[*] common-auth pam_unix line:"
grep pam_unix /etc/pam.d/common-auth
