#!/bin/bash
# Runs once inside the fresh Ubuntu chroot. Args: USERNAME
set -e
USER_NAME=${1:-nord}
export DEBIAN_FRONTEND=noninteractive

echo nord > /etc/hostname
grep -q ' nord$' /etc/hosts 2>/dev/null || echo '127.0.0.1 localhost nord' > /etc/hosts

# Android gates sockets on these GIDs (paranoid networking); mirror them so non-root users get network.
groupadd -g 3003 aid_inet      2>/dev/null || true
groupadd -g 3004 aid_net_raw   2>/dev/null || true
groupadd -g 3005 aid_net_admin 2>/dev/null || true
groupadd -g 1015 aid_sdcard_rw 2>/dev/null || true
usermod -a -G aid_inet,aid_net_raw _apt 2>/dev/null || true

apt-get update
apt-get -y upgrade
apt-get -y install --no-install-recommends \
    sudo openssh-server bash-completion locales tzdata ca-certificates \
    nano vim-tiny less curl wget iproute2 iputils-ping procps htop git

ln -sf /usr/share/zoneinfo/Europe/Istanbul /etc/localtime
echo Europe/Istanbul > /etc/timezone

if ! id "$USER_NAME" >/dev/null 2>&1; then
    useradd -m -s /bin/bash -G sudo,aid_inet,aid_net_raw,aid_sdcard_rw "$USER_NAME"
    usermod -p "*" "$USER_NAME"   # locked "!" account is refused by sshd when UsePAM=no
fi
echo "$USER_NAME ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/90-$USER_NAME
chmod 440 /etc/sudoers.d/90-$USER_NAME

# sshd: key-only login; keys are copied in by the installer
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
sed -i 's/^#\?UsePAM.*/UsePAM no/' /etc/ssh/sshd_config
ssh-keygen -A

mkdir -p /etc/nordlinux
echo "first boot done"
