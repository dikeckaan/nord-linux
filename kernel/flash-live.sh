#!/bin/bash
# Write kernel/out/nord-boot.img to boot_a of a running nord-linux (over the USB network), verify, reboot.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); IMG=$HERE/out/nord-boot.img
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@${NORD_HOST:-172.16.42.1}"
H=$(shasum -a 256 "$IMG" | cut -c1-64); S=$(stat -f%z "$IMG")
$SSH 'cat > /tmp/b.img' < "$IMG"
$SSH "D=\$(readlink -f /dev/disk/by-partlabel/boot_a)
grep -q '^PARTNAME=boot_a\$' /sys/class/block/\${D##*/}/uevent || { echo 'boot_a not found'; exit 9; }
[ \"\$(sha256sum /tmp/b.img | cut -c1-64)\" = '$H' ] || { echo 'copy corrupted'; exit 8; }
dd if=/tmp/b.img of=\$D bs=1M conv=fsync 2>/dev/null
[ \"\$(head -c $S \$D | sha256sum | cut -c1-64)\" = '$H' ] || { echo 'readback mismatch'; exit 7; }
echo FLASH_OK; sync
# A clean reboot unmounts the filesystems before UFS goes down (reboot -f left ext4 journals
# aborted). If shutdown hangs, systemd's RebootWatchdogSec=30 resets the board; the initramfs
# rescue system has no systemd, so fall back to an emergency sync, remount and reboot there.
if command -v systemctl >/dev/null && [ -d /run/systemd/system ]; then
	(sleep 1; systemctl reboot) >/dev/null 2>&1 &
else
	(sleep 1; echo 1 > /proc/sys/kernel/sysrq; for k in s u b; do echo \$k > /proc/sysrq-trigger; sleep 1; done) >/dev/null 2>&1 &
fi"
# wait for the board to go down (a clean shutdown takes a while), then for it to come back
for i in $(seq 1 60); do ping -c1 -t1 ${NORD_HOST:-172.16.42.1} >/dev/null 2>&1 || break; sleep 2; done
for i in $(seq 1 60); do ping -c1 -t1 ${NORD_HOST:-172.16.42.1} >/dev/null 2>&1 && { echo "back up"; exit 0; }; sleep 2; done
echo "no USB network after reboot"; exit 1
