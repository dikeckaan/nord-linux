#!/bin/bash
# Wait for the phone to show up (fastboot or nord-linux over USB networking) and deploy the current build:
# fastboot -> flash boot_a, erase dtbo_a, make slot a active, reboot into Linux;
# Linux    -> install the kernel modules, the given overlay paths and cache/sensor-debs plus the
#             distro packages they need, then flash-live the kernel (which reboots).
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 root@172.16.42.1"
PATHS=("$@")
while true; do
	if fastboot devices 2>/dev/null | grep -q fastboot; then
		echo "$(date +%T) fastboot: flashing"
		fastboot erase dtbo_a && fastboot flash boot_a "$ROOT/kernel/out/nord-boot.img" &&
			fastboot set_active a && fastboot reboot
		sleep 30; continue
	fi
	if ping -c1 -t1 172.16.42.1 >/dev/null 2>&1 && $SSH true 2>/dev/null; then
		sleep 20   # let boot settle
		echo "$(date +%T) linux up: installing modules"
		KV=$(tar tzf "$ROOT/kernel/out/modules.tar.gz" | sed -n 's|^usr/lib/modules/\([^/]*\)/.*|\1|p' | head -1)
		$SSH "tar -C / -xzf - && depmod -a $KV && echo modules ok" < "$ROOT/kernel/out/modules.tar.gz"
		echo "$(date +%T) installing overlay: ${PATHS[*]}"
		(cd "$ROOT/rootfs/overlay" && COPYFILE_DISABLE=1 tar cf - --no-xattrs "${PATHS[@]}") |
			$SSH 'tar xof - -C / && systemctl daemon-reload && echo overlay ok'
		if ls "$ROOT"/cache/sensor-debs/*.deb >/dev/null 2>&1; then
			echo "$(date +%T) installing packages"
			$SSH 'rm -rf /tmp/debs && mkdir /tmp/debs'
			for d in "$ROOT"/cache/sensor-debs/*.deb; do $SSH "cat > /tmp/debs/${d##*/}" < "$d"; done
			$SSH 'export DEBIAN_FRONTEND=noninteractive; timeout 900 apt-get -q update; timeout 900 apt-get -q install -y --allow-downgrades hexagonrpcd neard neard-tools libcamera-tools gstreamer1.0-libcamera pipewire-libcamera gnome-snapshot /tmp/debs/*.deb && apt-mark hold iio-sensor-proxy libssc && echo packages ok'
		fi
		echo "$(date +%T) flashing kernel"
		"$ROOT/kernel/flash-live.sh"
		echo "$(date +%T) done"; exit 0
	fi
	sleep 5
done
