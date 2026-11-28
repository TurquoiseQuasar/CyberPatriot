#!/usr/bin/env bash
#
# BEFORE RUNNING: open a second terminal, run `sudo -i`, and leave it open. Don't close it until the script is done AND `sudo -k; sudo ls` works in a new terminal.
# Everything shown on screen is logged to ~/hardening-<date>.log (typed passwords are not shown, so they are not logged, so enter them elsewhere).

if [[ -z "$HARDEN_LOGGED" ]] && command -v script > /dev/null; then
    export HARDEN_LOGGED=1
    LOG="$HOME/hardening-$(date +%F-%H%M).log"
    echo "Logging to $LOG"
    exec script -q -e -a "$LOG" -c "$(printf '%q ' bash "$(readlink -f "$0")")"
fi

in_list() { local x=$1; shift; for i in "$@"; do [[ "$i" == "$x" ]] && return 0; done; return 1; }
confirm() { local a; read -rp "$1 (y/n) " -n 1 a; echo; [[ $a =~ ^[Yy]$ ]]; }

backup() {
    if [[ -e "$1" && ! -e "$1.bak" ]]; then
        sudo cp -p "$1" "$1.bak"
    fi
}

echo "Beginning script for initial hardening of the Linux Mint desktop."

ME=${SUDO_USER:-$(whoami)}   # never delete or demote the account running this script
if [[ "$ME" == "root" ]]; then
    read -rp "You are running as root. Enter YOUR login username (it will be protected): " ME
fi

read -rp "Please enter all users, including admins (NO commas, use spaces): " -a users
read -rp "Please enter all admins (NO commas, use spaces): " -a admins

for a in "${admins[@]}"; do in_list "$a" "${users[@]}" || users+=("$a"); done

echo "[*] Authorized users:  ${users[*]:-none}"
echo "[*] Authorized admins: ${admins[*]:-none}"
echo "[*] Your account (never deleted or demoted): $ME"
if [[ ${#admins[@]} -eq 0 ]]; then
    echo "[!] No admins entered: the admin-group cleanup step will be skipped."
fi
if ! in_list "$ME" "${admins[@]}"; then
    echo "[!] $ME is not in the admin list. Double-check the README (you will be kept in sudo anyway)."
fi
confirm "Are these lists correct?" || { echo "Exiting; nothing was changed."; exit 1; }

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
KERNEL_CONF=/etc/sysctl.d/99-team.conf

KERNEL_SETTINGS=(
    "net.ipv4.tcp_syncookies = 1"
    "net.ipv4.tcp_rfc1337 = 1"
    "net.ipv4.ip_forward = 0"
    "net.ipv4.conf.all.rp_filter = 1"
    "net.ipv4.conf.default.rp_filter = 1"
    "net.ipv4.conf.all.accept_redirects = 0"
    "net.ipv4.conf.default.accept_redirects = 0"
    "net.ipv4.conf.all.secure_redirects = 0"
    "net.ipv4.conf.default.secure_redirects = 0"
    "net.ipv4.conf.all.send_redirects = 0"
    "net.ipv4.conf.default.send_redirects = 0"
    "net.ipv4.conf.all.accept_source_route = 0"
    "net.ipv4.conf.default.accept_source_route = 0"
    "net.ipv4.icmp_echo_ignore_broadcasts = 1"
    "net.ipv4.conf.all.log_martians = 1"
    "net.ipv6.conf.all.accept_redirects = 0"
    "net.ipv6.conf.default.accept_redirects = 0"
    "kernel.randomize_va_space = 2"
    "fs.protected_symlinks = 1"
    "fs.protected_hardlinks = 1"
    "fs.suid_dumpable = 0"
    "kernel.dmesg_restrict = 1"
)

echo "[*] Writing $KERNEL_CONF..."
printf '%s\n' "${KERNEL_SETTINGS[@]}" | sudo tee "$KERNEL_CONF" > /dev/null
sudo sysctl -p "$KERNEL_CONF"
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

echo "[*] Installing libpam-pwquality (waits up to 2 minutes if Update Manager holds the apt lock)..."
APT_OPTS=(-y -o DPkg::Lock::Timeout=120)
sudo apt-get -o DPkg::Lock::Timeout=120 update || echo "[!] apt-get update had errors; check the repositories (checklist section 3)"
if ! sudo apt-get install "${APT_OPTS[@]}" libpam-pwquality; then
    echo "[!] libpam-pwquality did NOT install. Close Update Manager and run: sudo apt install libpam-pwquality"
fi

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

echo "[*] pwquality.conf:"
grep -vE '^\s*(#|$)' "$PWQ"
echo "[*] common-password pam_unix line:"
grep pam_unix "$CP"

valid_pw() {
    local p=$1
    (( ${#p} >= 12 )) && [[ $p =~ [[:upper:]] && $p =~ [[:lower:]] && $p =~ [[:digit:]] && $p =~ [^[:alnum:]] ]]
}
while true; do
    read -rsp "Temporary password for new / blank-password accounts (12+ chars, upper, lower, digit, symbol): " TEMP_PW; echo
    if ! valid_pw "$TEMP_PW"; then
        echo "[!] That doesn't meet the password policy; try again."
        continue
    fi
    read -rsp "Type it again: " TEMP_PW2; echo
    [[ "$TEMP_PW" == "$TEMP_PW2" ]] && break
    echo "[!] They didn't match; try again."
done
unset TEMP_PW2

set_temp_pw() {
    local u=$1
    if printf '%s:%s\n' "$u" "$TEMP_PW" | sudo chpasswd; then
        sudo chage -d 0 "$u"      # must change password at first login
        echo "[+] Temporary password set for $u (must change it at next login)"
        return 0
    fi
    echo "[!] FAILED to set a password for $u. The policy may have rejected it (dictionary word, or it contains the username)."
    echo "    Fix by hand: sudo passwd $u"
    return 1
}

if adduser --help 2>&1 | grep -q -- '--comment'; then
    NAME_OPT=(--comment "")
else
    NAME_OPT=(--gecos "")
fi

mapfile -t human < <(awk -F: '$3 >= 1000 && $3 < 65534 {print $1}' /etc/passwd)
mapfile -t uid0  < <(awk -F: '$3 == 0 && $1 != "root" {print $1}' /etc/passwd)
mapfile -t nopw  < <(sudo awk -F: '$2 == "" {print $1}' /etc/shadow)
mapfile -t shells < <(awk -F: '$3 < 1000 && $1 != "root" && $7 !~ /(nologin|false|sync)$/ {print $1" ("$7")"}' /etc/passwd)

echo "[*] Human accounts:        ${human[*]:-none}"
echo "[*] Extra UID 0 accounts:  ${uid0[*]:-none}"
echo "[*] Accounts with NO pw:   ${nopw[*]:-none}"
echo "[*] System accounts with a login shell (review by hand): ${shells[*]:-none}"

for u in "${uid0[@]}"; do
    if in_list "$u" "${users[@]}"; then
        echo "[!] $u is authorized but has UID 0. NOT deleting. Fix by hand:"
        echo "    sudo vipw   (change $u's UID to an unused number >= 1000), then: sudo chown -R $u:$u /home/$u"
        continue
    fi
    echo "[!] $u has UID 0 and is not authorized (root-level backdoor)"
    confirm "    Delete $u?" && sudo userdel -f "$u"
done

for u in "${human[@]}"; do
    in_list "$u" "${users[@]}" && continue
    if [[ "$u" == "$ME" ]]; then echo "[*] Skipping $u (that's you)"; continue; fi
    echo "[!] $u is not on the authorized list"
    if confirm "    Delete $u?"; then
        sudo userdel -r "$u" 2>/dev/null || sudo userdel -f "$u"
    fi
done

for u in "${users[@]}"; do
    id "$u" &>/dev/null && continue
    echo "[+] $u is authorized but has no account"
    if confirm "    Create $u?"; then
        sudo adduser --disabled-password "${NAME_OPT[@]}" "$u" > /dev/null && set_temp_pw "$u"
    fi
done

mapfile -t nopw < <(sudo awk -F: '$2 == "" {print $1}' /etc/shadow)
for u in "${nopw[@]}"; do
    set_temp_pw "$u"
done

for user in "${users[@]}"; do
    id "$user" &>/dev/null && sudo chage -M 90 -m 1 -W 7 "$user"
done

mapfile -t still_blank < <(sudo awk -F: '$2 == "" {print $1}' /etc/shadow)
if [[ ${#still_blank[@]} -eq 0 ]]; then
    sudo sed -i -E '/pam_unix\.so/ s/[[:space:]]+nullok(_secure)?\b//g' /etc/pam.d/common-auth
    echo "[*] nullok removed. common-auth pam_unix line:"
    grep pam_unix /etc/pam.d/common-auth
else
    echo "[!] Still NO password: ${still_blank[*]}. nullok was NOT removed."
    echo "    Set their passwords (sudo passwd <user>), then run:"
    printf '%s\n' "    sudo sed -i -E '/pam_unix\.so/ s/[[:space:]]+nullok(_secure)?\b//g' /etc/pam.d/common-auth"
fi

if [[ ${#admins[@]} -eq 0 ]]; then
    echo "[!] No admins were entered; skipping admin-group cleanup"
else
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
fi

for a in "${admins[@]}"; do
    id "$a" &>/dev/null || continue
    if ! id -nG "$a" | grep -qw sudo; then
        echo "[+] Adding $a to sudo"
        sudo usermod -aG sudo "$a"
    fi
done

echo "[*] adm group (log access only, not admin; review manually): $(getent group adm | cut -d: -f4)"
echo "[*] Check sudoers manually. sudo grep -rn -E 'NOPASSWD|!authenticate' /etc/sudoers /etc/sudoers.d/"

while read -rp "Group to create (blank to skip): " g && [[ -n "$g" ]]; do
    getent group "$g" > /dev/null || sudo addgroup "$g"
    IFS=', ' read -rp "    Users to add to $g: " -a gm
    for m in "${gm[@]}"; do
        id "$m" &>/dev/null || { echo "    [!] No user named $m"; continue; }
        sudo adduser "$m" "$g"
    done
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
