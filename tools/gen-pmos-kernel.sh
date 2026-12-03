#!/bin/bash
# Refresh ports/postmarketos/linux-postmarketos-qcom-sm7250 from the kernel build: the patch series
# (lazybrar's avicii-mainline, then kernel/patches) and the config of the last kernel/build.sh.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); K=$ROOT/ports/postmarketos/linux-postmarketos-qcom-sm7250
find "$K" -maxdepth 1 -name '*.patch' -delete
i=1
for p in "$ROOT"/third_party/avicii-mainline/patches/*.patch; do
	cp "$p" "$K/$(printf %04d $i)-avicii-$(basename "$p" | sed 's/^[0-9]*-//')"; i=$((i+1))
done
for p in "$ROOT"/kernel/patches/*.patch; do
	cp "$p" "$K/$(printf %04d $i)-$(basename "$p" | sed 's/^[0-9]*-//')"; i=$((i+1))
done
cp "$ROOT/kernel/out/config" "$K/config-postmarketos-qcom-sm7250.aarch64"
# the source list of the APKBUILD
python3 - "$K" <<'P'
import os,re,sys
k=sys.argv[1]; p=os.path.join(k,'APKBUILD'); s=open(p).read()
patches=''.join('\t%s\n'%f for f in sorted(os.listdir(k)) if f.endswith('.patch'))
s=re.sub(r'(\t\$_config\n)(?:\t[^\n]*\.patch\n)*', lambda m: m.group(1)+patches, s)
open(p,'w').write(s)
P
echo "$((i-1)) patches"
