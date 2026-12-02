#!/bin/bash
# Build the rescue image (nord-boot with nord.rescue: initramfs only, SSH over USB) and write it to
# recovery_a of a running nord-linux. ABL boots recovery_a after a crash or on 'reboot recovery',
# so the phone stays reachable over SSH instead of landing in a recovery without adb.
# The stock (Axion) recovery is in backup/recovery_a.img.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
base=$(sed -n 's/^CMDLINE=${CMDLINE:-"\(.*\)"}$/\1/p' "$HERE/mkboot.sh")
cp "$HERE/out/nord-boot.img" "$HERE/out/nord-boot.img.keep"
CMDLINE="$base nord.rescue" "$HERE/mkboot.sh"
mv "$HERE/out/nord-boot.img" "$HERE/out/nord-rescue.img"
mv "$HERE/out/nord-boot.img.keep" "$HERE/out/nord-boot.img"
IMG=$HERE/out/nord-rescue.img
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@172.16.42.1"
H=$(shasum -a 256 "$IMG" | cut -c1-64); S=$(stat -f%z "$IMG")
$SSH 'cat > /tmp/r.img' < "$IMG"
$SSH "D=\$(readlink -f /dev/disk/by-partlabel/recovery_a)
grep -q '^PARTNAME=recovery_a\$' /sys/class/block/\${D##*/}/uevent || { echo 'recovery_a not found'; exit 9; }
[ \"\$(sha256sum /tmp/r.img | cut -c1-64)\" = '$H' ] || { echo 'copy corrupted'; exit 8; }
dd if=/tmp/r.img of=\$D bs=1M conv=fsync 2>/dev/null; rm /tmp/r.img
[ \"\$(head -c $S \$D | sha256sum | cut -c1-64)\" = '$H' ] || { echo 'readback mismatch'; exit 7; }
echo RECOVERY_FLASH_OK"
