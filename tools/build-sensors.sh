#!/bin/bash
# Build libssc 0.4.4 and iio-sensor-proxy 3.9 with Qualcomm Sensor Core (SSC) support as arm64 .debs for
# Ubuntu 26.04 (Ubuntu ships iio-sensor-proxy 3.8 without SSC and no libssc).
# Output: cache/sensor-debs/*.deb, full build log in logs/build-sensors.log
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/sensor-debs; mkdir -p "$OUT" "$ROOT/logs"
docker run --rm -i -v "$OUT:/out" ubuntu:26.04 bash -s <<'IN' 2>&1 | tee "$ROOT/logs/build-sensors.log"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get -q update
apt-get -q install -y git curl ca-certificates meson ninja-build pkg-config gcc libglib2.0-dev libqmi-glib-dev \
	libprotobuf-c-dev protobuf-c-compiler protobuf-compiler gobject-introspection libgirepository-2.0-dev libgudev-1.0-dev \
	libpolkit-gobject-1-dev udev systemd-dev
cd /tmp
git clone --depth 1 --branch v0.4.4 https://codeberg.org/DylanVanAssche/libssc.git
curl -sfL -o isp.tar.gz https://gitlab.freedesktop.org/hadess/iio-sensor-proxy/-/archive/3.9/iio-sensor-proxy-3.9.tar.gz
echo "a89c842f8db2a1a36c1c7c990434bb57fd905224459170cba2ec56e79f1272acc4cac4221937704d5e9247f957d86fde716d25e2d1ccb80d88fa643b47edfda6  isp.tar.gz" | sha512sum -c
tar xzf isp.tar.gz

mkpkg() { # name version depends dir
	mkdir -p "$4/DEBIAN"
	cat > "$4/DEBIAN/control" <<C
Package: $1
Version: $2
Architecture: arm64
Maintainer: nord-linux <build@nord>
Depends: $3
Description: $1 built for the OnePlus Nord (nord-linux)
C
	dpkg-deb -Zxz --root-owner-group -b "$4" "/out/${1}_${2}_arm64.deb"
}

cd /tmp/libssc
sed -i "s/^subdir('mocking')/# &/" meson.build   # DSP simulator for the tests only, needs Python
meson setup b --prefix=/usr --libdir=lib/aarch64-linux-gnu -Dbuildtype=release
meson compile -C b
DESTDIR=/tmp/p-ssc meson install -C b
meson install -C b   # also into the container, for the iio-sensor-proxy build
mkpkg libssc 0.4.4-0nord1 "libglib2.0-0t64, libqmi-glib5, libprotobuf-c1" /tmp/p-ssc

cd /tmp/iio-sensor-proxy-3.9
meson setup b --prefix=/usr -Dssc-support=enabled -Dsystemdsystemunitdir=/usr/lib/systemd/system
meson compile -C b
DESTDIR=/tmp/p-isp meson install -C b
mkpkg iio-sensor-proxy 3.9-0nord1 "libssc (>= 0.4.4), libgudev-1.0-0, libpolkit-gobject-1-0, dbus" /tmp/p-isp
ls -la /out
find /tmp/p-ssc /tmp/p-isp -type f
IN
