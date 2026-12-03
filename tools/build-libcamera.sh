#!/bin/bash
# Rebuild Ubuntu's libcamera with rootfs/patches/libcamera. Output: cache/libcamera-debs/
# libcamera 0.7's CPU software ISP applies the white balance gains (and the colour matrix) to the
# raw value including the black level and takes the black level off only afterwards, once: the
# black level comes out multiplied by the red and blue gains and casts dim pictures magenta.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/libcamera-debs; mkdir -p "$OUT" "$ROOT/logs"
docker run --rm -i -v "$OUT:/out" -v "$ROOT/rootfs/patches/libcamera:/p:ro" ubuntu:26.04 bash -s <<'IN' 2>&1 | tee "$ROOT/logs/build-libcamera.log"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
sed -i "s/^Types: deb$/Types: deb deb-src/" /etc/apt/sources.list.d/ubuntu.sources
apt-get -q update
apt-get -q install -y dpkg-dev devscripts
cd /tmp && apt-get -q source libcamera && cd libcamera-0.7.0
apt-get -q build-dep -y .
for p in /p/*.patch; do patch -p1 < "$p"; done
v=$(dpkg-parsechangelog -S Version)
DEBEMAIL=build@nord DEBFULLNAME=nord-linux dch -v "${v}nord4" "software ISP: gains on the signal above the black level; sensor helpers for imx586, imx616, hi846, gc5035; sane parameters before the IPA has sent any."
DEB_BUILD_OPTIONS="nocheck nodoc parallel=$(nproc)" dpkg-buildpackage -us -uc -b
cp ../*nord4*_arm64.deb /out/
ls /out
IN
