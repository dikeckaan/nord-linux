#!/bin/bash
# Try the postmarketOS root image of tools/pmos-build.sh on the phone without touching Android:
# copy it to /images/pmos.img on nordroot and let the initramfs boot it once (boot-once). It runs
# with the kernel of the Ubuntu system (our modules are added to the image), so this tests the
# pmOS userspace and the device package, not the pmOS kernel.
# The image gets: /boot optional (the split boot partition is not there), Wi-Fi connections of
# the Ubuntu system, root SSH with the key of this machine, and a reboot back to nordroot after
# 20 minutes unless /nordroot/var/lib/nord/pmos-keep exists.
# Usage: tools/pmos-try.sh [--boot]
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
IMG=$ROOT/cache/pmos/oneplus-avicii-root.img
H=${NORD_HOST:-nord.local}
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@$H"
PUB=$(cat ~/.ssh/id_ed25519.pub 2>/dev/null || cat ~/.ssh/id_rsa.pub)

zstd -T0 -3 -c "$IMG" | $SSH 'mkdir -p /images && zstd -dq -o /images/pmos.img.new && mv /images/pmos.img.new /images/pmos.img'
$SSH PUB="'$PUB'" 'bash -s' <<'EOF'
set -euo pipefail
M=/mnt/pmos; mkdir -p $M
mount -o loop /images/pmos.img $M
trap 'umount $M' EXIT
# our kernel's modules
rm -rf $M/lib/modules/$(uname -r)
cp -a /lib/modules/$(uname -r) $M/lib/modules/
# no boot partition here
sed -i 's|^\(UUID=[^ ]* /boot .*\)defaults\? *0 0|\1|; s|^\(UUID=[^ ]* /boot [^ ]* \)\([^ ]*\)|\1\2,nofail|' $M/etc/fstab
# Wi-Fi of the Ubuntu system (generated from netplan at runtime)
mkdir -p $M/etc/NetworkManager/system-connections
for f in /run/NetworkManager/system-connections/*.nmconnection; do
	# Wi-Fi only: the profiles of lo and docker0 break the loopback and DNS there
	grep -q "^type=wifi" "$f" && install -m 600 "$f" $M/etc/NetworkManager/system-connections/
done
# root SSH with our key
mkdir -p $M/root/.ssh; echo "$PUB" > $M/root/.ssh/authorized_keys; chmod 700 $M/root/.ssh; chmod 600 $M/root/.ssh/authorized_keys
mkdir -p $M/etc/ssh/sshd_config.d
echo "PermitRootLogin prohibit-password" > $M/etc/ssh/sshd_config.d/50-nord-try.conf
for u in sshd.service sshd.socket; do
	[ -f $M/usr/lib/systemd/system/$u ] && ln -sf /usr/lib/systemd/system/$u $M/etc/systemd/system/multi-user.target.wants/$u || true
done
# back to nordroot after 20 minutes
cat > $M/etc/systemd/system/nord-try-guard.service <<'U'
[Unit]
Description=Reboot to nordroot unless kept
[Service]
Type=oneshot
ExecStart=/bin/sh -c '[ -e /nordroot/var/lib/nord/pmos-keep ] || systemctl reboot'
U
cat > $M/etc/systemd/system/nord-try-guard.timer <<'U'
[Unit]
Description=Reboot to nordroot after 20 minutes
[Timer]
OnBootSec=20min
[Install]
WantedBy=timers.target
U
mkdir -p $M/etc/systemd/system/timers.target.wants
ln -sf ../nord-try-guard.timer $M/etc/systemd/system/timers.target.wants/nord-try-guard.timer
grep " /boot " $M/etc/fstab
ls $M/lib/modules
EOF
if [ "${1:-}" = "--boot" ]; then
	$SSH 'rm -f /var/lib/nord/pmos-keep; echo images/pmos.img > /var/lib/nord/boot-once; sync; systemctl reboot' || true
fi
