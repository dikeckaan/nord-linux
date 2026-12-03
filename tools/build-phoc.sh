#!/bin/bash
# Rebuild Ubuntu's phoc with rootfs/patches/phoc. Output: cache/phoc-debs/
# phoc took a mode picked through wlr-output-management (Settings, wlr-randr) only when it was the
# preferred one, so the panel's 90 Hz mode could not be selected at run time.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/phoc-debs; mkdir -p "$OUT" "$ROOT/logs"
docker run --rm -i -v "$OUT:/out" -v "$ROOT/rootfs/patches/phoc:/p:ro" ubuntu:26.04 bash -s <<'IN' 2>&1 | tee "$ROOT/logs/build-phoc.log"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
sed -i "s/^Types: deb$/Types: deb deb-src/" /etc/apt/sources.list.d/ubuntu.sources
apt-get -q update
apt-get -q install -y dpkg-dev devscripts
cd /tmp && apt-get -q source phoc && cd phoc-*/
apt-get -q build-dep -y .
for p in /p/*.patch; do patch -p1 < "$p"; done
v=$(dpkg-parsechangelog -S Version)
DEBEMAIL=build@nord DEBFULLNAME=nord-linux dch -v "${v}nord1" "output: apply any mode a client picks, not only the preferred one."
DEB_BUILD_OPTIONS="nocheck nodoc parallel=$(nproc)" dpkg-buildpackage -us -uc -b
cp ../*nord1*_arm64.deb /out/
ls /out
IN
