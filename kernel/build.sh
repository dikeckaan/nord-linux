#!/bin/bash
# Build the mainline kernel for OnePlus Nord (avicii) inside the nord-kbuild container.
# Source tree and objects live in the nord-ksrc Docker volume (case-sensitive filesystem).
# Output: kernel/out/{Image.gz,sm7250-oneplus-avicii.dtb,config}
# Optional add-ons in private/<name>/ (separate repositories, not in this one; see README):
# kernel/patches/*.patch are applied after ours, drivers/ is built as out-of-tree modules.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$HERE")
TAG=${KERNEL_TAG:-v7.4-rc5}
UPSTREAM_REV=71944476a1394d0e6faa6ee95fb157a29dce6943   # lazybrar/avicii-mainline, 2026-10-25
mkdir -p "$HERE/out"
if [ ! -d "$ROOT/third_party/avicii-mainline" ]; then
	git clone -q https://github.com/lazybrar/avicii-mainline "$ROOT/third_party/avicii-mainline"
fi
git -C "$ROOT/third_party/avicii-mainline" checkout -q "$UPSTREAM_REV"

docker run --rm -i \
  -v nord-ksrc:/src \
  -v "$ROOT/third_party/avicii-mainline:/upstream:ro" \
  -v "$HERE:/nord" \
  -v "$ROOT/private:/private:ro" \
  -e TAG="$TAG" nord-kbuild bash -s <<'EOF'
set -euo pipefail
cd /src
# one tree per base tag; the tag is fetched shallow
if [ ! -d "linux-$TAG" ]; then
	git init -q "linux-$TAG"
	git -C "linux-$TAG" remote add origin https://github.com/torvalds/linux.git
	git -C "linux-$TAG" fetch -q --depth 1 origin tag "$TAG"
fi
cd "linux-$TAG"
git config user.email build@nord; git config user.name build
# Re-apply patches from a clean base every time so the tree always matches the repo.
git am --abort 2>/dev/null || true; rm -rf .git/rebase-apply
git reset -q --hard HEAD && git clean -qfdx
git checkout -q -B nord "$TAG"
# kernel/base: lazybrar's avicii-mainline series (SoC and board support), rebased on $TAG
for p in /nord/base/*.patch /nord/patches/*.patch /private/*/kernel/patches/*.patch; do
	[ -e "$p" ] || continue; echo "applying $p"; git am -q "$p"
done
O=/src/out
mkdir -p $O
# LOCALVERSION= (set but empty) stops setlocalversion from appending "+" for the git tree, so the
# release is exactly 7.x-rcN + CONFIG_LOCALVERSION and stays the same from build to build.
mk() { make -s O=$O ARCH=arm64 LOCALVERSION= "$@"; }
mk defconfig
ARCH=arm64 scripts/kconfig/merge_config.sh -m -O $O $O/.config /upstream/config/avicii*.config /nord/config/*.config >/dev/null
mk olddefconfig
mk -j"$(nproc)" Image.gz qcom/sm7250-oneplus-avicii.dtb modules
rm -rf $O/modroot; mk INSTALL_MOD_PATH=$O/modroot INSTALL_MOD_STRIP=1 modules_install
# out-of-tree modules of the private add-ons, built from a copy (the mount is read-only)
for d in /private/*/drivers; do
	[ -e "$d/Makefile" ] || continue
	w=/src/ext/$(basename "$(dirname "$d")"); rm -rf "$w"; mkdir -p "$w"; cp -r "$d"/. "$w"/
	echo "building modules in $d"
	mk M="$w" modules
	mk M="$w" INSTALL_MOD_PATH=$O/modroot INSTALL_MOD_STRIP=1 INSTALL_MOD_DIR=extra modules_install
done
rm -f $O/modroot/lib/modules/*/build $O/modroot/lib/modules/*/source  # before the move below
# usrmerged rootfs: ship usr/lib/modules so extracting at / never touches the /lib symlink
mkdir -p $O/modroot/usr && mv $O/modroot/lib $O/modroot/usr/lib
tar -C $O/modroot -czf /nord/out/modules.tar.gz usr
cp $O/arch/arm64/boot/Image.gz $O/arch/arm64/boot/dts/qcom/sm7250-oneplus-avicii.dtb /nord/out/
cp $O/.config /nord/out/config
# report config symbols we asked for but did not get
for f in /nord/config/*.config; do
  grep -E '^CONFIG_' "$f" | while IFS= read -r l; do grep -qxF "$l" $O/.config || echo "MISSING: $l"; done
done
echo "built $(mk kernelrelease)"
EOF
