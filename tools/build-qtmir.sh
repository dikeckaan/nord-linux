#!/bin/bash
# Build UBports' qtmir (the Lomiri commit the 26.04 image carries) with
# ports/ubuntu-touch/patches/qtmir. Output: cache/ut/qtmir-debs/
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/ut/qtmir-debs; mkdir -p "$OUT" "$ROOT/logs"
REV=${QTMIR_REV:-325ac7d08369374594f94f46ef57c3accf28dc81}
docker run --rm -i --platform linux/arm64 -e REV="$REV" -v "$OUT:/out" -v "$ROOT/ports/ubuntu-touch:/ut:ro" ubuntu:26.04 bash -s <<'IN' 2>&1 | tee "$ROOT/logs/build-qtmir.log"
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
cp /ut/ubports.gpg /etc/apt/trusted.gpg.d/ubports.gpg
echo "deb http://repo.ubports.com/ 26.04-1.x main" > /etc/apt/sources.list.d/ubports.list
apt-get -q update
apt-get -q install -y git devscripts equivs
git clone -q https://gitlab.com/ubports/development/core/qtmir.git /src && cd /src && git checkout -q "$REV"
for p in /ut/patches/qtmir/*.patch; do git apply "$p"; done
mk-build-deps -i -r -t "apt-get -y --no-install-recommends" debian/control
# the version of the repository build, so ours sorts above it
v=$(apt-cache policy qtmir-common | awk '/Candidate/{print $2}')
DEBEMAIL=build@nord DEBFULLNAME=nord-linux dch -v "${v}nord1" "Touch area in native pixels (Lomiri on KMS)."
DEB_BUILD_OPTIONS="nocheck nodoc parallel=$(nproc)" dpkg-buildpackage -us -uc -b
cp ../*nord1*.deb /out/
ls /out
IN
