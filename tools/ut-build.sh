#!/bin/bash
# Make an Ubuntu Touch image for the OnePlus Nord from UBports' generic arm64 PDK image (26.04):
# cache/ut/ubuntu-touch-pdk-img-arm64.raw.xz -> cache/ut/ubuntu-touch.img.zst (ext4, booted once from
# nordroot by the initramfs: echo images/ubuntu-touch.img > /var/lib/nord/boot-once).
# Adds the kernel modules, the device services and settings of rootfs/overlay, SSH, and a guard
# that reboots back to the system on nordroot unless /nordroot/var/lib/nord/ut-keep exists.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); C=$ROOT/cache/ut
PUBKEY=$(cat ~/.ssh/id_ed25519.pub 2>/dev/null || cat ~/.ssh/id_rsa.pub)
# The image is 23 GiB, mostly empty: work in a Docker volume with sparse files, and bring back only
# the compressed result.
docker run --rm -i --privileged --platform linux/arm64 -v ut-work:/w -v "$C:/c" -v "$ROOT:/r:ro" -e PUBKEY="$PUBKEY" ubuntu:26.04 bash -s <<'IN'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get -qq update >/dev/null; apt-get -qq install -y rsync e2fsprogs fdisk util-linux xz-utils zstd python3 >/dev/null
# the root filesystem is the biggest Linux partition of the MBR
# head and dd stop reading early: xz then dies of SIGPIPE, which is expected
(xz -dc /c/ubuntu-touch-pdk-img-arm64.raw.xz 2>/dev/null || true) | head -c 512 > /w/mbr
read -r START COUNT < <(python3 -c "
import struct
d=open('/w/mbr','rb').read()
p=[struct.unpack('<II',d[446+16*i+8:446+16*i+16]) for i in range(4) if d[446+16*i+4]==0x83]
print(*max(p,key=lambda x:x[1]))")
echo "rootfs: sector $START, $COUNT sectors"
rm -f /w/src.img
(xz -dc /c/ubuntu-touch-pdk-img-arm64.raw.xz 2>/dev/null || true) | dd of=/w/src.img bs=512 skip=$START count=$COUNT iflag=fullblock conv=sparse status=none
[ $(stat -c %s /w/src.img) -eq $((COUNT * 512)) ] || { echo "short rootfs: $(stat -c %s /w/src.img)"; exit 1; }
mkdir -p /src /dst; mount -o loop,ro /w/src.img /src
rm -f /w/ubuntu-touch.img; truncate -s 14G /w/ubuntu-touch.img
mkfs.ext4 -q -L ubuntu-touch /w/ubuntu-touch.img
mount -o loop /w/ubuntu-touch.img /dst
rsync -aHAX /src/ /dst/
umount /src; rm -f /w/src.img
# kernel modules (only ours: the PDK's generic kernel is for the VM)
rm -rf /dst/usr/lib/modules/*-nord
tar -C /dst -xzf /r/kernel/out/modules.tar.gz
# What the PDK (a VM image) lacks on the phone: the Qualcomm modem daemons (Wi-Fi runs in the
# modem), ModemManager, Mir's KMS platform; and libhybris must not be the EGL vendor (no Android
# drivers here, Mesa's freedreno drives the Adreno 620).
for m in proc sys dev dev/pts; do mount --bind /$m /dst/$m; done
mv /dst/etc/resolv.conf /dst/etc/resolv.conf.ut; cp /etc/resolv.conf /dst/etc/resolv.conf
chroot /dst sh -c "DEBIAN_FRONTEND=noninteractive apt-get -qq update && DEBIAN_FRONTEND=noninteractive apt-get -qq install -y --no-install-recommends rmtfs tqftpserv protection-domain-mapper qrtr-tools modemmanager libqmi-utils hexagonrpcd mir-platform-graphics-gbm-kms23 >/dev/null"
chroot /dst dpkg-divert --local --rename --divert /usr/share/glvnd/egl_vendor.d/10_libhybris.json.nord-disabled --add /usr/share/glvnd/egl_vendor.d/10_libhybris.json
chroot /dst systemctl enable rmtfs tqftpserv pd-mapper qrtr-ns ModemManager ssh >/dev/null 2>&1 || true
rm -f /dst/etc/resolv.conf; mv /dst/etc/resolv.conf.ut /dst/etc/resolv.conf
for m in dev/pts dev sys proc; do umount /dst/$m; done
# device services and settings from the Ubuntu image (same release, same paths)
O=/r/rootfs/overlay
for f in usr/local/sbin/nord-firmware usr/local/sbin/nord-modem usr/local/sbin/nord-modem-guard \
	usr/local/sbin/nord-sim usr/local/sbin/nord-bluetooth usr/local/sbin/nord-camera-fw \
	usr/local/lib/nord-camera etc/systemd/system/nord-firmware.service etc/systemd/system/nord-modem.service \
	etc/systemd/system/nord-modem-guard.service etc/systemd/system/nord-bluetooth.service \
	etc/systemd/system/nord-camera-fw.service etc/systemd/system/hexagonrpcd.service.d \
	etc/systemd/system/pd-mapper.service.d etc/systemd/system/rmtfs.service.d etc/systemd/system/tqftpserv.service.d \
	etc/systemd/system.conf.d etc/systemd/logind.conf.d/20-nord-nosuspend.conf etc/systemd/sleep.conf.d \
	usr/share/alsa/ucm2 usr/share/libcamera etc/udev/rules.d etc/environment.d usr/lib/firmware; do
	[ -e "$O/$f" ] || continue
	mkdir -p "/dst/$(dirname "$f")"; cp -a "$O/$f" "/dst/$(dirname "$f")/"
done
for u in nord-firmware nord-modem nord-modem-guard nord-bluetooth nord-camera-fw; do
	w=$(sed -n 's/^WantedBy=//p' /dst/etc/systemd/system/$u.service | head -1); w=${w:-multi-user.target}
	mkdir -p /dst/etc/systemd/system/$w.wants; ln -sf ../$u.service /dst/etc/systemd/system/$w.wants/$u.service
done
# the phone has no EFI or second disk: nothing to mount from the VM's fstab
echo "# Ubuntu Touch on the OnePlus Nord: root is a loop image on nordroot (see the initramfs)" > /dst/etc/fstab
echo nord-ut > /dst/etc/hostname
cp /r/ports/ubuntu-touch/deviceinfo/oneplus-avicii.yaml /dst/etc/deviceinfo/devices/
# Lomiri on KMS in a logind session instead of lightdm and lomiri-system-compositor
cp -r /r/ports/ubuntu-touch/overlay/. /dst/
rm -f /dst/etc/systemd/system/display-manager.service
mkdir -p /dst/etc/systemd/system/graphical.target.wants
ln -sf ../nord-lomiri-session.service /dst/etc/systemd/system/graphical.target.wants/nord-lomiri-session.service
# repowerd talks to the system compositor: the shim stands in for it
mkdir -p /dst/etc/systemd/system/multi-user.target.wants
ln -sf ../nord-lsc-shim.service /dst/etc/systemd/system/multi-user.target.wants/nord-lsc-shim.service
# keyd grabs the touchscreen and turns it into a pointer
ln -sf /dev/null /dst/etc/systemd/system/keyd.service
# Wi-Fi from the system on nordroot, SSH for root with the developer's key
cat > /dst/usr/local/sbin/nord-ut-setup <<'S'
#!/bin/sh
# Wi-Fi of the system on nordroot (mounted at /nordroot by the initramfs): Ubuntu keeps its
# NetworkManager connections as netplan files; NetworkManager reads what netplan generates.
mkdir -p /etc/netplan
for f in /nordroot/etc/netplan/*.yaml; do
	[ -e "$f" ] || continue
	install -m600 "$f" /etc/netplan/
done
netplan generate || true
S
chmod 755 /dst/usr/local/sbin/nord-ut-setup
cat > /dst/etc/systemd/system/nord-ut-setup.service <<'S'
[Unit]
Description=Nord: Wi-Fi connections from the system on nordroot
Before=NetworkManager.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/nord-ut-setup
[Install]
WantedBy=multi-user.target
S
ln -sf ../nord-ut-setup.service /dst/etc/systemd/system/multi-user.target.wants/nord-ut-setup.service
# Unattended tries: go back to nordroot after 20 minutes unless someone keeps this system.
cat > /dst/etc/systemd/system/nord-ut-guard.service <<'S'
[Unit]
Description=Nord: reboot to the system on nordroot unless /nordroot/var/lib/nord/ut-keep exists
ConditionPathExists=!/nordroot/var/lib/nord/ut-keep
[Service]
Type=oneshot
ExecStart=/bin/systemctl reboot
S
cat > /dst/etc/systemd/system/nord-ut-guard.timer <<'S'
[Unit]
Description=Nord: return to nordroot after 20 minutes
[Timer]
OnBootSec=20min
[Install]
WantedBy=timers.target
S
mkdir -p /dst/etc/systemd/system/timers.target.wants
ln -sf ../nord-ut-guard.timer /dst/etc/systemd/system/timers.target.wants/nord-ut-guard.timer
mkdir -p /dst/root/.ssh; echo "$PUBKEY" > /dst/root/.ssh/authorized_keys; chmod 700 /dst/root/.ssh; chmod 600 /dst/root/.ssh/authorized_keys
mkdir -p /dst/etc/ssh/sshd_config.d; echo "PermitRootLogin prohibit-password" > /dst/etc/ssh/sshd_config.d/10-nord.conf
ls /dst/lib/systemd/system | grep -c "ssh" || true
du -sh /dst; df -h /dst | tail -1
umount /dst
e2fsck -fp /w/ubuntu-touch.img >/dev/null || true
resize2fs -M /w/ubuntu-touch.img 2>&1 | tail -1
zstd -q -T0 -f /w/ubuntu-touch.img -o /c/ubuntu-touch.img.zst
ls -la /c
IN
