#!/bin/bash
# Build the postmarketOS packages (ports/postmarketos) and a Phosh image with pmbootstrap, in a
# privileged arm64 container. Work dir: the pmos-work Docker volume. Output: cache/pmos/
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=$ROOT/cache/pmos; mkdir -p "$OUT" "$ROOT/logs"
docker run --rm -i --privileged --platform linux/arm64 -e CHECK_ONLY="${CHECK_ONLY:-}" \
  -v pmos-work:/work -v "$ROOT/third_party/pmaports:/pmaports-src:ro" \
  -v "$ROOT/ports/postmarketos:/ports:ro" -v "$OUT:/out" alpine:edge sh -s <<'IN' 2>&1 | tee "$ROOT/logs/pmos-build.log"
set -eu
apk add -q pmbootstrap git sudo rsync coreutils procps
id pmos >/dev/null 2>&1 || adduser -D pmos
echo "pmos ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/pmos
mkdir -p /work/aports /work/pmb; chown pmos /work /work/aports /work/pmb
rsync -a --delete /pmaports-src/ /work/aports/
for p in /ports/*/; do [ -f "$p/APKBUILD" ] || continue; rsync -a --delete "$p" /work/aports/device/testing/$(basename "$p")/; done
chown -R pmos /work/aports
git -C /work/aports config --global --add safe.directory '*' 2>/dev/null || true
su pmos -c 'git config --global --add safe.directory "*"'
mkdir -p /home/pmos/.config
cat > /home/pmos/.config/pmbootstrap_v3.cfg <<CFG
[pmbootstrap]
aports = /work/aports
work = /work/pmb
device = oneplus-avicii
ui = phosh
ui_extras = False
user = user
hostname = nord
systemd = always
keymap =
locale = en_US.UTF-8
timezone = Europe/Istanbul
extra_packages = none
kernel = stable
build_pkgs_on_install = True
is_default_channel = False

[providers]

[mirrors]
CFG
chown -R pmos /home/pmos/.config
[ -s /work/pmb/version ] || { echo 8 > /work/pmb/version; chown pmos /work/pmb/version; }
P="pmbootstrap -y"
su pmos -c "$P checksum linux-postmarketos-qcom-sm7250 && $P checksum device-oneplus-avicii"
su pmos -c "$P kconfig check linux-postmarketos-qcom-sm7250" > /out/kconfig-check.txt 2>&1 || true
if [ -n "${CHECK_ONLY:-}" ]; then grep -E "ERROR|passed" /out/kconfig-check.txt | tail -5; exit 0; fi
su pmos -c "$P build --arch aarch64 linux-postmarketos-qcom-sm7250"
su pmos -c "$P build --force --arch aarch64 device-oneplus-avicii"
# a failed install leaves a half-made rootfs chroot behind
su pmos -c "$P zap"
su pmos -c "$P install --split --password 147147"
su pmos -c "$P export /tmp/exp" || true
cp -L /tmp/exp/boot.img /tmp/exp/oneplus-avicii*.img /out/ 2>/dev/null || ls -la /tmp/exp
# keep the generated checksums
for p in /ports/*/; do [ -f "$p/APKBUILD" ] || continue; n=$(basename "$p"); cp /work/aports/device/testing/$n/APKBUILD /out/$n.APKBUILD; done
ls -la /out
IN
