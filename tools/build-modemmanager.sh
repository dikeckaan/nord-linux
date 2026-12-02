#!/bin/bash
# Rebuild Ubuntu's ModemManager with rootfs/patches/modemmanager. Output: cache/mm-debs/
# 1.25.95 crashes (use-after-free in mm-netlink) when a second multiplexed bearer is connected,
# which is what 81voltd does for the IMS (VoLTE) bearer: the upstream fix 9317cbc4 is not released.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/mm-debs; mkdir -p "$OUT" "$ROOT/logs"
docker run --rm -i -v "$OUT:/out" -v "$ROOT/rootfs/patches/modemmanager:/p:ro" ubuntu:26.04 bash -s <<'IN' 2>&1 | tee "$ROOT/logs/build-modemmanager.log"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
sed -i "s/^Types: deb$/Types: deb deb-src/" /etc/apt/sources.list.d/ubuntu.sources
apt-get -q update
apt-get -q install -y dpkg-dev devscripts quilt
cd /tmp && apt-get -q source modemmanager && cd modemmanager-1.25.95
apt-get -q build-dep -y .
for p in /p/*.patch; do patch -p1 < "$p"; done
v=$(dpkg-parsechangelog -S Version)
DEBEMAIL=build@nord DEBFULLNAME=nord-linux dch -v "${v}nord1" "netlink: fix use-after-free calling completion_fn (upstream 9317cbc4)."
DEB_BUILD_OPTIONS="nocheck nodoc" dpkg-buildpackage -us -uc -b
cp ../modemmanager_*nord*_arm64.deb ../libmm-glib0_*nord*_arm64.deb /out/
ls /out
IN
