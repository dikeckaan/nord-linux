#!/bin/bash
# Rebuild Ubuntu's 81voltd with rootfs/patches/81voltd. Output: cache/81voltd-debs/
# 81voltd creates the IMS bearer with only an APN, so the modem starts it on its default (internet)
# profile and mobile data next to VoLTE fails with "call-already-present"; the patch pins each
# bearer to the modem profile that carries its APN.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/81voltd-debs; mkdir -p "$OUT" "$ROOT/logs"
docker run --rm -i -v "$OUT:/out" -v "$ROOT/rootfs/patches/81voltd:/p:ro" ubuntu:26.04 bash -s <<'IN' 2>&1 | tee "$ROOT/logs/build-81voltd.log"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
sed -i "s/^Types: deb$/Types: deb deb-src/" /etc/apt/sources.list.d/ubuntu.sources
apt-get -q update
apt-get -q install -y dpkg-dev devscripts
cd /tmp && apt-get -q source 81voltd && cd 81voltd-1.1.0
apt-get -q build-dep -y .
for p in /p/*.patch; do patch -p1 < "$p"; done
v=$(dpkg-parsechangelog -S Version)
DEBEMAIL=build@nord DEBFULLNAME=nord-linux dch -v "${v}nord1" "Pin bearers to the modem profile of their APN."
DEB_BUILD_OPTIONS="nocheck nodoc" dpkg-buildpackage -us -uc -b
cp ../81voltd_*nord*_arm64.deb /out/
ls /out
IN
