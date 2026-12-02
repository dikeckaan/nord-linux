#!/bin/bash
# Rebuild Ubuntu's hexagonrpcd with rootfs/patches/hexagonrpcd. Output: cache/sensor-debs/
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/sensor-debs; mkdir -p "$OUT" "$ROOT/logs"
docker run --rm -i -v "$OUT:/out" -v "$ROOT/rootfs/patches/hexagonrpcd:/p:ro" ubuntu:26.04 bash -s <<'IN' 2>&1 | tee "$ROOT/logs/build-hexagonrpcd.log"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
sed -i "s/^Types: deb$/Types: deb deb-src/" /etc/apt/sources.list.d/ubuntu.sources
apt-get -q update
apt-get -q install -y dpkg-dev devscripts quilt
cd /tmp && apt-get -q source hexagonrpcd && cd hexagonrpc*-0.4.0
apt-get -q build-dep -y .
for p in /p/*.patch; do patch -p1 < "$p"; done
DEBEMAIL=build@nord DEBFULLNAME=nord-linux dch -v 0.4.0-1nord2 "SM7250: serve sns_reg_version, keep serving after unsupported calls."
DEB_BUILD_OPTIONS=nocheck dpkg-buildpackage -us -uc -b
cp ../hexagonrpcd_*nord*_arm64.deb ../libhexagonrpc0.4_*nord*_arm64.deb /out/
ls /out
IN
