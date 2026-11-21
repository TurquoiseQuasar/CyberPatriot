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


in_list() { local x=$1; shift; for i in "$@"; do [[ "$i" == "$x" ]] && return 0; done; return 1; }
confirm() { local a; read -rp "$1 (y/n) " -n 1 a; echo; [[ $a =~ ^[Yy]$ ]]; }

ME=${SUDO_USER:-$(whoami)}   # never delete or demote the account running this script

for a in "${admins[@]}"; do in_list "$a" "${users[@]}" || users+=("$a"); done
read -rsp "Temporary password for new / blank-password accounts: " TEMP_PW; echo

# ---------- 7a: Audit ----------
mapfile -t human < <(awk -F: '$3 >= 1000 && $3 < 65534 {print $1}' /etc/passwd)
mapfile -t uid0  < <(awk -F: '$3 == 0 && $1 != "root" {print $1}' /etc/passwd)
mapfile -t nopw  < <(sudo awk -F: '$2 == "" {print $1}' /etc/shadow)

echo "[*] Human accounts:        ${human[*]:-none}"
echo "[*] Extra UID 0 accounts:  ${uid0[*]:-none}"
echo "[*] Accounts with NO pw:   ${nopw[*]:-none}"

# UID 0 backdoors (userdel -f only: their home may be /root, so no -r)
for u in "${uid0[@]}"; do
    echo "[!] $u has UID 0 (root-level backdoor)"
    confirm "    Delete $u?" && sudo userdel -f "$u"
done

# Unauthorized human accounts
for u in "${human[@]}"; do
    in_list "$u" "${users[@]}" && continue
    if [[ "$u" == "$ME" ]]; then echo "[*] Skipping $u (that's you)"; continue; fi
    echo "[!] $u is not on the authorized list"
    if confirm "    Delete $u?"; then
        sudo userdel -r "$u" 2>/dev/null || sudo userdel -f "$u"
    fi
done

# Authorized users that don't exist yet
for u in "${users[@]}"; do
    id "$u" &>/dev/null && continue
    echo "[+] $u is authorized but has no account"
    if confirm "    Create $u?"; then
        sudo adduser --disabled-password --gecos "" "$u" > /dev/null
        echo "$u:$TEMP_PW" | sudo chpasswd
        sudo chage -d 0 "$u"      # must change password at first login
    fi
done

# Accounts with no password
for u in "${nopw[@]}"; do
    echo "[+] Setting temporary password for $u"
    echo "$u:$TEMP_PW" | sudo chpasswd
    sudo chage -d 0 "$u"
done

# ---------- 7b: Admin groups ----------
for g in sudo admin wheel; do
    getent group "$g" > /dev/null || continue
    IFS=, read -ra members <<< "$(getent group "$g" | cut -d: -f4)"
    for m in "${members[@]}"; do
        in_list "$m" "${admins[@]}" && continue
        if [[ "$m" == "$ME" ]]; then echo "[*] Not removing $m from $g (that's you)"; continue; fi
        echo "[-] Removing $m from $g"
        sudo gpasswd -d "$m" "$g" > /dev/null
    done
done

for a in "${admins[@]}"; do
    id "$a" &>/dev/null || continue
    if ! id -nG "$a" | grep -qw sudo; then
        echo "[+] Adding $a to sudo"
        sudo usermod -aG sudo "$a"
    fi
done

echo "[*] adm group (log access, review manually): $(getent group adm | cut -d: -f4)"

# Optional: create groups and add members
while read -rp "Group to create (blank to skip): " g && [[ -n "$g" ]]; do
    getent group "$g" > /dev/null || sudo addgroup "$g"
    IFS=', ' read -rp "    Users to add to $g: " -a gm
    for m in "${gm[@]}"; do sudo adduser "$m" "$g"; done
done

# ---------- 7c: Disable root login ----------
echo "[*] Locking root password"
sudo passwd -l root

SSHD=/etc/ssh/sshd_config
if [[ -f "$SSHD" ]]; then
    SSH_SETTINGS=(
        "PermitRootLogin no"
        "PermitEmptyPasswords no"
        "Protocol 2"
        "X11Forwarding no"
        "MaxAuthTries 4"
    )
    sudo cp "$SSHD" "$SSHD.bak"

    shopt -s nullglob
    files=("$SSHD" /etc/ssh/sshd_config.d/*.conf)
    shopt -u nullglob

    # Remove our block from a previous run
    sudo sed -i '/^# BEGIN team hardening/,/^# END team hardening/d' "$SSHD"

    # Comment out every other occurrence (main file, drop-ins, Match blocks)
    for s in "${SSH_SETTINGS[@]}"; do
        key=${s%% *}
        for f in "${files[@]}"; do
            sudo sed -i -E "s/^[[:space:]]*(${key})([[:space:]])/# disabled by team script: \1\2/I" "$f"
        done
    done

    # sshd uses the FIRST value it sees, so put ours at the very top
    {
        echo "# BEGIN team hardening"
        printf '%s\n' "${SSH_SETTINGS[@]}"
        echo "# END team hardening"
        sudo cat "$SSHD"
    } | sudo tee "$SSHD.new" > /dev/null && sudo mv "$SSHD.new" "$SSHD"

    if sudo sshd -t; then
        sudo systemctl restart ssh 2>/dev/null || sudo systemctl restart sshd
        echo "[*] SSH restarted. Effective settings:"
        sudo sshd -T | grep -Ei '^(permitrootlogin|permitemptypasswords|x11forwarding|maxauthtries) '
    else
        echo "[!] sshd config test failed; restoring backup"
        sudo cp "$SSHD.bak" "$SSHD"
    fi
else
    echo "[*] No sshd_config found (SSH not installed); skipping SSH settings"
fi
