#!/bin/bash
# Write kernel/out/nord-boot.img to boot_a of a running nord-linux (over the USB network), verify, reboot.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); IMG=$HERE/out/nord-boot.img
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@172.16.42.1"
H=$(shasum -a 256 "$IMG" | cut -c1-64); S=$(stat -f%z "$IMG")
$SSH 'cat > /tmp/b.img' < "$IMG"
$SSH "D=\$(readlink -f /dev/disk/by-partlabel/boot_a)
grep -q '^PARTNAME=boot_a\$' /sys/class/block/\${D##*/}/uevent || { echo 'boot_a not found'; exit 9; }
[ \"\$(sha256sum /tmp/b.img | cut -c1-64)\" = '$H' ] || { echo 'copy corrupted'; exit 8; }
dd if=/tmp/b.img of=\$D bs=1M conv=fsync 2>/dev/null
[ \"\$(head -c $S \$D | sha256sum | cut -c1-64)\" = '$H' ] || { echo 'readback mismatch'; exit 7; }
echo FLASH_OK; sync; (sleep 1; reboot -f) >/dev/null 2>&1 & (sleep 12; echo 1 > /proc/sys/kernel/sysrq; echo b > /proc/sysrq-trigger) >/dev/null 2>&1 &"
sleep 12
for i in $(seq 1 45); do ping -c1 -t1 172.16.42.1 >/dev/null 2>&1 && { echo "back up"; exit 0; }; sleep 2; done
echo "no USB network after reboot"; exit 1
