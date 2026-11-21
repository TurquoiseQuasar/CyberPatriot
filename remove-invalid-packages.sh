#!/usr/bin/env bash
packages = ([vsftpd pure-ftpd apache2 nginx samba smbd nfs-kernel-server telnetd inetutils-telnetd snmpd rsh-server cups avahi-daemon john hydra nmap zenmap wireshark tshark ophcrack aircrack nikto sqlmap hashcat medusa netcat ettercap kismet telnet])
for package in "${packages[@]}"; do
    sudo apt purge “$package”
done
