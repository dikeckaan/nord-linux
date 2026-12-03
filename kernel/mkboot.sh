#!/bin/bash
# Pack kernel/out/{Image.gz,dtb} + an Alpine bring-up initramfs into a header v2 boot image:
# kernel/out/nord-boot.img
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
CMDLINE=${CMDLINE:-"watchdog.handle_boot_enabled=0 softlockup_panic=1 hardlockup_panic=1 console=tty0 fbcon=font:TER16x32 loglevel=4 printk.devkmsg=on no_console_suspend ath10k_core.coredump_mask=0 fw_devlink.sync_state=timeout deferred_probe_timeout=300 cma=256M rdinit=/init panic=5"}
if [ -z "${PUBKEY:-}" ]; then
	for k in ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub; do [ -f "$k" ] && { PUBKEY=$(cat "$k"); break; }; done
fi
PUBKEY=${PUBKEY:-}
PKGS="busybox busybox-extras dropbear iproute2 iw wpa_supplicant rmtfs tqftpserv qrtr
      libqmi qmi-utils modemmanager dbus eudev polkit linux-firmware-ath10k linux-firmware-qcom e2fsprogs dosfstools util-linux-misc
      strace less nano ca-certificates curl"

# 1. Alpine rootfs for the initramfs (native arm64 container)
mkdir -p "$(dirname "$HERE")/firmware"
docker run --rm -i --platform linux/arm64 -v "$HERE:/nord" -v "$(dirname "$HERE")/firmware:/fw:ro" -e PKGS="$PKGS" -e PUBKEY="$PUBKEY" alpine:edge sh -s <<'IN'
set -e
R=/tmp/root; mkdir -p $R/etc/apk
cp -r /etc/apk/keys $R/etc/apk/; cp /etc/apk/repositories $R/etc/apk/
echo https://dl-cdn.alpinelinux.org/alpine/edge/testing >> $R/etc/apk/repositories
apk add -q --root $R --initdb --no-scripts --no-cache alpine-baselayout $PKGS
# pd-mapper is not packaged in Alpine: build it from linux-msm
apk add -q --no-cache build-base git qrtr-dev xz-dev >/dev/null
git clone -q https://github.com/linux-msm/pd-mapper /tmp/pdm && make -s -C /tmp/pdm >/dev/null
install -m 755 /tmp/pdm/pd-mapper $R/usr/bin/pd-mapper
gcc -O2 -static -o $R/usr/bin/rebootto /nord/initramfs/rebootto.c
apk add -q --root $R --no-scripts --no-cache xz-libs
# --no-scripts skipped busybox's trigger: create the applet links ourselves
chroot $R /bin/busybox --install -s
PATH=$PATH:/usr/lib/polkit-1; for a in mount sleep ln sed reboot watchdog busybox-extras hostname setsid dropbear rmtfs tqftpserv pd-mapper qmicli rebootto udevd udevadm dbus-daemon ModemManager mmcli polkitd; do
	chroot $R sh -c "command -v $a" >/dev/null || { echo "missing applet: $a"; exit 1; }
done
# keep only the ath10k WCN3990 firmware
find $R/lib/firmware/ath10k -mindepth 1 -maxdepth 1 ! -name WCN3990 -exec rm -rf {} +
# linux-firmware-qcom pulls in other firmware: keep only ath10k and qcom
find $R/lib/firmware -mindepth 1 -maxdepth 1 ! -name ath10k ! -name qcom -exec rm -rf {} +
# keep only the Adreno 620 microcode (SQE, GMU) from linux-firmware-qcom
find $R/lib/firmware/qcom -mindepth 1 ! -name 'a650_sqe.fw*' ! -name 'a650_gmu.bin*' -exec rm -rf {} + 2>/dev/null || true
mkdir -p $R/root/.ssh && echo "$PUBKEY" > $R/root/.ssh/authorized_keys && chmod 700 $R/root/.ssh && chmod 600 $R/root/.ssh/authorized_keys
sed -i 's|^root:[^:]*:|root::|' $R/etc/shadow
# system users that --no-scripts did not create (dbus, polkit config references)
grep -q ^messagebus: $R/etc/passwd || { echo "messagebus:x:100:101:messagebus:/run/dbus:/sbin/nologin" >> $R/etc/passwd; echo "messagebus:x:101:" >> $R/etc/group; }
grep -q ^polkitd: $R/etc/passwd || { echo "polkitd:x:102:102:polkitd:/var/lib/polkit:/sbin/nologin" >> $R/etc/passwd; echo "polkitd:x:102:" >> $R/etc/group; }
mkdir -p $R/var/lib/dbus
echo nord > $R/etc/hostname; printf 'nameserver 1.1.1.1\n' > $R/etc/resolv.conf
# device firmware pulled from Android's /vendor/firmware (firmware/vendor, not in git)
FWD=$R/lib/firmware/qcom/sm7250/oneplus/avicii; mkdir -p $FWD
# (adb pull /vendor/firmware/ipa_fws.* /vendor/firmware/a620_zap.* firmware/vendor/)
[ -d /fw/vendor ] && cp /fw/vendor/ipa_fws.* /fw/vendor/a620_zap.* $FWD/ 2>/dev/null || true
# The GPU microcode comes from linux-firmware-qcom above: Android's copies are too old (SQE < 95).
ls $FWD | grep -q ipa_fws.mdt || echo "WARNING: firmware/vendor/ipa_fws.* missing: no mobile data"
ls $FWD | grep -q a620_zap.mdt || echo "WARNING: firmware/vendor/a620_zap.* missing: no GPU acceleration"
install -m 755 /nord/initramfs/nord-sim /nord/initramfs/nord-data $R/usr/bin/
mkdir -p $R/var/lib/polkit && chmod 700 $R/var/lib/polkit
install -m 755 /nord/initramfs/init $R/init
(cd $R && find . | cpio -o -H newc -R 0:0 2>/dev/null | gzip -6) > /nord/out/initramfs.cpio.gz
du -sh $R; ls -la /nord/out/initramfs.cpio.gz
IN

# 2. boot image
docker run --rm -i -v "$HERE:/nord" -e CMDLINE="$CMDLINE" nord-kbuild bash -s <<'IN'
set -e
mkbootimg --header_version 2 --kernel /nord/out/Image.gz --ramdisk /nord/out/initramfs.cpio.gz \
  --dtb /nord/out/sm7250-oneplus-avicii.dtb --pagesize 4096 --base 0x0 --kernel_offset 0x8000 \
  --ramdisk_offset 0x1000000 --tags_offset 0x100 --dtb_offset 0x1f00000 \
  --cmdline "$CMDLINE" -o /nord/out/nord-boot.img
s=$(stat -c%s /nord/out/nord-boot.img); echo "nord-boot.img $((s/1048576)) MiB (boot partition: 96 MiB)"
[ $s -lt 100663296 ]
IN
