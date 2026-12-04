#!/bin/bash
# Refresh ports/postmarketos/linux-postmarketos-qcom-sm7250 from the kernel build: the patch series
# (lazybrar's avicii-mainline, then kernel/patches) and the config of the last kernel/build.sh.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); K=$ROOT/ports/postmarketos/linux-postmarketos-qcom-sm7250
find "$K" -maxdepth 1 -name '*.patch' -delete
i=1
for p in "$ROOT"/kernel/base/*.patch; do
	cp "$p" "$K/$(printf %04d $i)-avicii-$(basename "$p" | sed 's/^[0-9]*-//')"; i=$((i+1))
done
for p in "$ROOT"/kernel/patches/*.patch; do
	cp "$p" "$K/$(printf %04d $i)-$(basename "$p" | sed 's/^[0-9]*-//')"; i=$((i+1))
done
# the config of kernel/build.sh plus ports/postmarketos/pmos-community.config, resolved with clang and rustc
# as the package builds it (CFI and Rust only exist in an LLVM build)
T=$(mktemp -d); cat "$ROOT/kernel/out/config" "$ROOT/ports/postmarketos/pmos-community.config" > "$T/.config"
docker run --rm -v nord-ksrc:/src:ro -v "$T:/o" alpine:edge sh -ec '
apk add -q clang lld llvm make bison flex perl gcc musl-dev openssl-dev elfutils-dev linux-headers pahole rust rust-src rust-bindgen >/dev/null
make -s -C /src/linux-$(ls /src | grep -m1 "^linux-v" | sed s/linux-//) ARCH=arm64 LLVM=1 O=/o olddefconfig 2>&1 | grep -v "override: reassigning" || true'
lost=$(grep -v "^#" "$ROOT/ports/postmarketos/pmos-community.config" | grep . | while IFS= read -r l; do grep -qxF "$l" "$T/.config" || echo "$l"; done)
[ -z "$lost" ] || { echo "not taken: $lost" >&2; exit 1; }
cp "$T/.config" "$K/config-postmarketos-qcom-sm7250.aarch64"; rm -rf "$T"
# the source list of the APKBUILD
python3 - "$K" <<'P'
import os,re,sys
k=sys.argv[1]; p=os.path.join(k,'APKBUILD'); s=open(p).read()
patches=''.join('\t%s\n'%f for f in sorted(os.listdir(k)) if f.endswith('.patch'))
s=re.sub(r'(\t\$_config\n)(?:\t[^\n]*\.patch\n)*', lambda m: m.group(1)+patches, s)
open(p,'w').write(s)
P
echo "$((i-1)) patches"
