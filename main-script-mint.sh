#!/usr/bin/env bash
#
# Open a second terminal, run `sudo -i`, and leave it open. Don't close it until the script is done AND `sudo -k; sudo ls` works in a new terminal.
# Everything shown on screen is logged to ~/hardening-<date>.log (typed passwords are NOT shown, so thus they are not logged, so enter them elsewhere
# ACTUALLY REMEMBER TO DO THAT THIS TIME PLS NO MORE BRICKING VMS

if [[ -z "$HARDEN_LOGGED" ]] && command -v script > /dev/null; then
    export HARDEN_LOGGED=1
    LOG="$HOME/hardening-$(date +%F-%H%M).log"
    echo "Logging to $LOG"
    exec script -q -e -a "$LOG" -c "$(printf '%q ' bash "$(readlink -f "$0")")"
fi

backup() {
    if [[ -e "$1" && ! -e "$1.bak" ]]; then
        sudo cp -p "$1" "$1.bak"
    fi
}

echo "Beginning script for initial hardening of the Linux Mint virtual machine."
APT_OPTS=(-y)
sudo apt-get update

echo "Turning on firewall..."
read -rp "What should be allowed through the firewall? (e.g. ssh, 80/tcp, 21/tcp): " permitted
sudo ufw default deny incoming
sudo ufw default allow outgoing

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
KNL_CONF=/etc/sysctl.d/99-team.conf

KNL_SETTINGS=(
    "net.ipv4.ip_forward = 0"
    "net.ipv4.tcp_syncookies = 1"
    "net.ipv4.conf.all.accept_redirects = 0"
    "net.ipv4.conf.default.accept_redirects = 0"
    "net.ipv6.conf.all.accept_redirects = 0"
    "net.ipv6.conf.default.accept_redirects = 0"
    "net.ipv4.conf.all.secure_redirects = 0"
    "net.ipv4.conf.default.secure_redirects = 0"
    "net.ipv4.conf.all.send_redirects = 0"
    "net.ipv4.conf.default.send_redirects = 0"
    "net.ipv4.conf.all.accept_source_route = 0"
    "net.ipv4.conf.default.accept_source_route = 0"
    "net.ipv4.conf.all.rp_filter = 1"
    "net.ipv4.conf.default.rp_filter = 1"
    "net.ipv4.conf.all.log_martians = 1"
    "net.ipv4.conf.default.log_martians = 1"
    "net.ipv4.icmp_echo_ignore_broadcasts = 1"
    "net.ipv4.icmp_ignore_bogus_error_responses = 1"
    "kernel.randomize_va_space = 2"
    "kernel.yama.ptrace_scope = 1"
    "kernel.kptr_restrict = 1"
    "kernel.dmesg_restrict = 1"
    "fs.suid_dumpable = 0"
    "fs.protected_hardlinks = 1"
    "fs.protected_symlinks = 1"
)

echo "[*] Writing $KNL_CONF..."
printf '%s\n' "${KNL_SETTINGS[@]}" | sudo tee "$KNL_CONF" > /dev/null
sudo sysctl -p "$KNL_CONF"
echo "[*] Other sysctl files can override these; check /etc/sysctl.conf and /etc/sysctl.d/ by hand (checklist section 2)."

echo "Securing Password Settings..."
PASS_DEFS=/etc/login.defs
backup "$PASS_DEFS"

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

echo "[*] Installing libpam-pwquality"
sudo apt-get install "${APT_OPTS[@]}" libpam-pwquality

for f in /etc/security/pwquality.conf /etc/pam.d/common-password /etc/pam.d/common-auth; do
    backup "$f"
done

PWQ=/etc/security/pwquality.conf
[[ -e "$PWQ" ]] || sudo touch "$PWQ"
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

if grep -q pam_pwquality /etc/pam.d/common-password; then
    echo "[*] pam_pwquality is enabled in common-password"
else
    echo "[!] pam_pwquality not found in common-password"
fi

CP=/etc/pam.d/common-password
sudo touch /etc/security/opasswd && sudo chmod 600 /etc/security/opasswd
for opt in remember=5 minlen=12; do
    k=${opt%%=*}
    if sudo grep -qE "^password.*pam_unix\.so.*\b${k}=" "$CP"; then
        sudo sed -i -E "/^password.*pam_unix\.so/ s/\b${k}=[0-9]+/${opt}/" "$CP"
    else
        sudo sed -i -E "/^password.*pam_unix\.so/ s/$/ ${opt}/" "$CP"
    fi
done

echo "[*] pwquality.conf:"
grep -vE '^\s*(#|$)' "$PWQ"
echo "[*] common-password pam_unix line:"
grep pam_unix "$CP"

mapfile -t human < <(awk -F: '$3 >= 1000 && $3 < 65534 {print $1}' /etc/passwd)
mapfile -t uid0  < <(awk -F: '$3 == 0 && $1 != "root" {print $1}' /etc/passwd)
mapfile -t nopw  < <(sudo awk -F: '$2 == "" {print $1}' /etc/shadow)
mapfile -t shells < <(awk -F: '$3 < 1000 && $1 != "root" && $7 !~ /(nologin|false|sync)$/ {print $1" ("$7")"}' /etc/passwd)

echo "[*] Human accounts:        ${human[*]:-none}"
echo "[*] Extra UID 0 accounts:  ${uid0[*]:-none}"
echo "[*] Accounts with NO pw:   ${nopw[*]:-none}"
echo "[*] System accounts with a login shell: ${shells[*]:-none}"
echo "[*] adm group: $(getent group adm | cut -d: -f4)"
echo "[*] Check sudoers manually. sudo grep -rn -E 'NOPASSWD|!authenticate' /etc/sudoers /etc/sudoers.d/"
echo "[*] Applying password aging to human accounts"
for usr in "${human[@]}"; do
    sudo chage -M 90 -m 1 -W 7 "$usr"
    echo "    $usr: $(sudo chage -l "$usr" | grep -i 'last password change')"
done
echo "[*] Locking root password"
sudo passwd -l root

SSHD=/etc/ssh/sshd_config
if [[ -f "$SSHD" ]]; then
    SSH_SETTINGS=(
        "PermitRootLogin no"
        "PermitEmptyPasswords no"
        "X11Forwarding no"
        "MaxAuthTries 4"
    )
    backup "$SSHD"

    shopt -s nullglob
    files=("$SSHD" /etc/ssh/sshd_config.d/*.conf)
    shopt -u nullglob

    RUNBAK=$(mktemp -d)
    for i in "${!files[@]}"; do sudo cp -p "${files[$i]}" "$RUNBAK/$i"; done

    sudo sed -i '/^# BEGIN team hardening/,/^# END team hardening/d' "$SSHD"

    for s in "${SSH_SETTINGS[@]}"; do
        key=${s%% *}
        for f in "${files[@]}"; do
            sudo sed -i -E "s/^[[:space:]]*(${key})([[:space:]])/# disabled by team script: \1\2/I" "$f"
        done
    done

    {
        echo "# BEGIN team hardening"
        printf '%s\n' "${SSH_SETTINGS[@]}"
        echo "# END team hardening"
        sudo cat "$SSHD"
    } | sudo tee "$SSHD.new" > /dev/null && sudo mv "$SSHD.new" "$SSHD"

    if sudo sshd -t; then
        sudo systemctl restart ssh 2>/dev/null || sudo systemctl restart sshd
        echo "[*] SSH restarted. Current:"
        sudo sshd -T | grep -Ei '^(permitrootlogin|permitemptypasswords|x11forwarding|maxauthtries) '
    else
        echo "[!] sshd config test failed. Restoring every SSH config file from before this run"
        for i in "${!files[@]}"; do sudo cp -p "$RUNBAK/$i" "${files[$i]}"; done
    fi
    sudo rm -rf "$RUNBAK"
else
    echo "[*] No sshd_config found. Skipping SSH settings"
fi

echo
echo "Done. Before closing your root terminal, open a NEW terminal and run: sudo -k; sudo ls"
echo "Original copies of changed files are saved next to them as *.bak"
echo "Run those commands. They are the only way to be able to fix things if something goes really wrong in this."
