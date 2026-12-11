1. Forensics Questions ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
   1. Helper commands:
      1. To search the whole disk for a file named something: `find / -iname '*<word>*' 2>/dev/null`
      2. To search inside files for a piece of text: `grep -rIl '<text>' /home 2>/dev/null`
      3. To show a file's details: `stat <path>`
      4. To decode base64 (usually ends in "=" or "=="): `echo '<text>' | base64 -d`
2. Firewall ![Static Badge](https://img.shields.io/badge/Covered_By_Script-green)
   1. Unless otherwise instructed, turn on the ufw firewall
   2. Open the terminal
   3. Run:
      ```
      sudo ufw default deny incoming
      sudo ufw default allow outgoing
      sudo ufw allow ssh   # only for services the README requires, e.g. ssh, 80/tcp, 21/tcp
      sudo ufw logging on
      sudo ufw enable
      sudo ufw status verbose
      ```
   4. Set the kernel settings:
   5. Add the following to `/etc/sysctl.d/99-team.conf`:
      ```
      net.ipv4.tcp_syncookies = 1
      net.ipv4.ip_forward = 0
      net.ipv4.conf.all.rp_filter = 1
      net.ipv4.conf.default.rp_filter = 1
      net.ipv4.conf.all.accept_redirects = 0
      net.ipv4.conf.all.send_redirects = 0
      net.ipv4.conf.all.accept_source_route = 0
      net.ipv4.icmp_echo_ignore_broadcasts = 1
      net.ipv4.conf.all.log_martians = 1
      net.ipv6.conf.all.accept_redirects = 0
      kernel.randomize_va_space = 2
      fs.protected_symlinks = 1
      fs.protected_hardlinks = 1
      fs.suid_dumpable = 0
      kernel.dmesg_restrict = 1
      ```
   6. Apply with `sudo sysctl -p /etc/sysctl.d/99-team.conf`
   7. Check the following files for values disabling these settings: `/etc/sysctl.conf` and `/etc/sysctl.d/`
3. Update applications: ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
   1. The file `/etc/apt/apt.conf.d/20auto-upgrades` should contain:
      ```
      APT::Periodic::Update-Package-Lists "1";
      APT::Periodic::Unattended-Upgrade "1";
      ```
   2. Check to verify no hidden commands stating otherwise with `apt-config dump | grep Periodic`
   3. Check to make certain no sketchy repositories or disabled repositories:
      1. Run: `grep -rn . /etc/apt/sources.list /etc/apt/sources.list.d/`
      2. Then run `apt-cache policy | grep http`
      3. Check `/etc/apt/sources.list.d/official-package-repositories.list` and `/etc/apt/sources.list` for items in need of modification
   4. Run: `sudo apt update && sudo apt upgrade -y`
4. Password Policy ![Static Badge](https://img.shields.io/badge/Covered_By_Script-green)
   1. Open the terminal
   2. Run: `sudo gedit /etc/login.defs`
      1. To find the section: type Ctrl+F and then "PASS_MAX_DAYS"
      2. Modify the policy as follows:
         ```
         PASS_MAX_DAYS	90
         PASS_MIN_DAYS	1
         PASS_WARN_AGE	7
         ```
   3. Run for each user: `sudo chage -M 90 -m 1 -W 7 <user>`
   3. Add to `/etc/security/pwquality.conf`:
      ```
      minlen = 12
      ucredit = -1
      lcredit = -1
      dcredit = -1
      ocredit = -1
      dictcheck = 1
      usercheck = 1
      enforce_for_root
      ```
   4. Run: `sudo sed -i -E '/^password.*pam_unix\.so/ s/$/ remember=5 minlen=12/' /etc/pam.d/common-password`
   5. Only after every account has a password (see Users and Groups), run: `sudo sed -i -E '/pam_unix\.so/ s/ nullok//' /etc/pam.d/common-auth`
5. Account Policies ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
   1. Open the terminal
      1. Before starting, open a second terminal and run `sudo -i` to keep a root shell open in case a PAM mistake locks you out
   2. Run: `sudo touch /usr/share/pam-configs/faillock`
   3. Run: `sudo gedit /usr/share/pam-configs/faillock`
      1. In the file type the following:
         ```
         Name: Enforce failed login attempt counter
         Default: no
         Priority: 0
         Auth-Type: Primary
         Auth:
             [default=die]   pam_faillock.so authfail
             sufficient  pam_faillock.so authsucc
         ```
   2. Save the file and close
   4. Run: `sudo touch /usr/share/pam-configs/faillock_notify`
   5. Run: `sudo gedit /usr/share/pam-configs/faillock_notify`
      1. In the file type the following:
         ```
         Name: Notify on failed login attempts
         Default: no
         Priority: 1024
         Auth-Type: Primary
         Auth:
             requisite   pam_faillock.so preauth
         ```
   2. Save the file and close
   6. Run: `sudo pam-auth-update`
      1. Select:
         1. Notify on failed login attempts
         2. Enforce failed login attempt counter
      2. Select `<Ok>` and close
   7. Run: `sudo gedit /etc/security/faillock.conf` and set:
      ```
      deny = 5
      unlock_time = 900
      ```
   8. In a new terminal, test with `sudo -k; sudo ls` before closing the root shell
6. Login Policies ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
   1. Run to check for inaccurate settings: `grep -rn -E 'autologin|allow-guest' /etc/lightdm/ /usr/share/lightdm/`
      1. Make sure any `autologin-user=` line is removed, and `allow-guest=false`
   2. Then, check `/etc/lightdm/lightdm.conf`
   3. Ensure work is saved, then run `sudo systemctl restart lightdm`
7. Users and Groups ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
   1. Identify users and their respective privileges
      Run the following:
      ```
      awk -F: '$3 >= 1000 && $3 < 65534 {print $1}' /etc/passwd   # human accounts
      awk -F: '$3 == 0 {print $1}' /etc/passwd   # anything but root here is a backdoor
      sudo awk -F: '$2 == "" {print $1}' /etc/shadow   # accounts with NO password
      ```
   1. Add users: `sudo adduser <user>`
      1. To force a user to change password on login: `sudo chage -d 0 username`
   2. Remove an unauthorized user: `sudo userdel -r <user>`
      1. If doesn't work: `sudo userdel -f <user>`
   3. To add a password to an account with no password:
      1. Run: `sudo passwd <user>`
   2. Identify groups and their respective users
      1. To find admin users: `getent group sudo adm`
         1. Revoke admin rights with: `sudo gpasswd -d <user> sudo`
      2. To add a group: `addgroup [groupname]`
      3. To add a user to a group: `adduser [username] [groupname]`
   3. Disable root login
      1. Run: `sudo passwd -l root`
      2. Go to `/etc/ssh/sshd_config` and add:
         ```
         PermitRootLogin no
         PermitEmptyPasswords no
         X11Forwarding no
         MaxAuthTries 4
         ```
   1. Also check `/etc/ssh/sshd_config.d/` for files that override these settings
   3. Check for errors with `sudo sshd -t`
   4. Run `sudo systemctl restart ssh`
   4. Modifying sudoers:
      1. Run: `sudo grep -rn -E 'NOPASSWD|!authenticate' /etc/sudoers /etc/sudoers.d/`
         1. Anything not justified by the README should be removed
      2. Edit with ONLY `sudo visudo` or `sudo visudo -f /etc/sudoers.d/<file>`
      3. Check with `sudo visudo -c`
8. Ports ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
   1. General commands:
      1. To see active ports: `sudo ss -tulpn`
      2. What program is using a certain port: `sudo lsof -i :<port> -P -n`
      3. To find what package installed a port:
         1. First run `readlink -f /proc/<pid>/exe` to get the path
         2. Then run `dpkg -S <path>`
         3. If no package installed it, likely close the port
   2. Necessary ports:
      1. 80 & 443 (http, https)
   3. Potential threats:
      1. 20-21, 23, 135, 411-412 (ftp, telnet, remote desktop, peer-peer)
   4. To close a port:
      1. First run: `sudo lsof -i :<port>`
      2. Then: `sudo apt purge <package>` (if applicable)
      3. Finally, run `sudo ss -tlnp | grep ':<port> '` to confirm closure
9. Services ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
   1. To open services view:
      1. Install stacer with the command `sudo apt-get install stacer`
      2. To run, type `stacer` in the terminal
      3. On the left sidebar, select the fourth option "Services"
   2. Services to remove:
      1. Consider removing (if not required by README):
         vsftpd, pure-ftpd, apache2, nginx, samba/smbd, nfs-kernel-server, telnetd/inetutils-telnetd, snmpd, rsh-server, cups (printing), avahi-daemon
      2. Almost certainly remove (unless README says otherwise):
         john, hydra, nmap, zenmap, wireshark, tshark, ophcrack, aircrack, nikto, sqlmap, hashcat, medusa, netcat, ettercap, kismet, telnet
      3. Games / non-work related items
10. Check files / file permissions: ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
    1. To find sketchy files that may need to be removed on a case-by-case basis:
      ```
      sudo find /home -type f \( -iname '*.mp3' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.avi' -o -iname '*.mov' -o -iname '*.wav' -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.jpg' -o -iname '*.png' -o -iname '*.gif' \) 2>/dev/null
      sudo find / -xdev -type f \( -iname '*.mp3' -o -iname '*.mp4' \) -not -path '/usr/share/*' 2>/dev/null
      sudo find /home -type f -iname '*pass*'
      sudo grep -rIl -i 'password' /home 2>/dev/null
      ```
   2. Key file permissions:
      1. Run:
         ```
         sudo chmod 640 /etc/shadow && sudo chown root:shadow /etc/shadow
         sudo chmod 640 /etc/gshadow && sudo chown root:shadow /etc/gshadow
         sudo chmod 644 /etc/passwd && sudo chown root:root /etc/passwd
         sudo chmod 644 /etc/group && sudo chown root:root /etc/group
         sudo chmod 440 /etc/sudoers && sudo chown root:root /etc/sudoers
         sudo chmod 750 /home/<user> && sudo chown <user>:<user> /home/<user>
         ```
   3. Run:
      ```
      sudo find / -xdev -type f -perm -0002 2>/dev/null   # writable by anyone
      sudo find / -xdev -perm -4000 -type f 2>/dev/null | sort   # SUID programs
      ```
   1. Check sketchy things with: `dpkg -S <path>`
   2. Then run `sudo chmod u-s <path>` to fix
11. Auditing: ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
    1. Enable auditing:
       1. Run: `sudo apt-get install auditd`
       2. Run: `sudo auditctl -e 1`
    2. To view/edit policies go to: `/etc/audit/auditd.conf` (rules go in `/etc/audit/rules.d/`)
    3. If using SSH, you may want to check SSH failed attempts
       1. Run: `grep 'sshd.*Failed' /var/log/auth.log | less`
    4. HOSTS File:
       1. Check `/etc/hosts` file
       2. Should only contain these lines (replace `<hostname>` with the output of `hostname`):
         ``` 
         127.0.0.1 localhost
         127.0.1.1 <hostname>
         ::1 ip6-localhost ip6-loopback
         ```
12. Removing Additional Sketchy Packages ![Static Badge](https://img.shields.io/badge/Not_Covered_By_Script-red)
    1. Check what was installed by hand using `apt-mark showmanual`
    2. Check the installation logs:
      ```
      grep " install " /var/log/dpkg.log
      zgrep " install " /var/log/dpkg.log.*.gz
      less /var/log/apt/history.log
      ```
    3. Check package descriptions for sketchy names: `dpkg -l | grep -iE "crack|hack|exploit|password|sniff|scan|torrent|game|keylog"`
    4. Check outside of apt packages:
      ```
      snap list
      ls /opt /usr/local/bin /usr/local/sbin
      ```
