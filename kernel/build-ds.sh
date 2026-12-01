#!/bin/bash
# Build the downstream (Android) 4.19 kernel for the OnePlus Nord as a reference kernel for Linux:
# sreeshankark/android_kernel_oneplus_avicii (NeverSettle), with the config of the running Android kernel
# (cache/dskern/config, from /proc/config.gz) plus /dev/mem and debugfs, without Clang LTO/CFI.
# Source lives in the nord-ds Docker volume. Output: kernel/out-ds/Image
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$HERE")
mkdir -p "$HERE/out-ds"
docker run --rm -i -v nord-ds:/src -v "$HERE:/nord" -v "$ROOT/cache/dskern:/cfg:ro" nord-dsbuild bash -s <<'EOF'
set -euo pipefail
cd /src/ds
O=/src/out
mkdir -p $O
cp /cfg/config $O/.config
for o in LTO_CLANG CFI_CLANG CFI_CLANG_SHADOW LTO STRICT_DEVMEM IO_STRICT_DEVMEM BBG KSU KSU_MANUAL_HOOK KSU_SUSFS KSU_TRACEPOINT_HOOK KSU_KPROBES_HOOK; do scripts/config --file $O/.config -d $o; done
scripts/config --file $O/.config -e LTO_NONE -e DEVMEM -e DEBUG_FS -e DEBUG_FS_ALLOW_ALL
MK="make -s O=$O ARCH=arm64 LLVM=1 CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip CLANG_TRIPLE=aarch64-linux-gnu- KCFLAGS=-Wno-error"
$MK olddefconfig
grep -E "^CONFIG_(DEVMEM|DEBUG_FS|LTO_CLANG|CFI_CLANG)=" $O/.config || true
$MK -j"$(nproc)" Image 2>&1 | grep -vE "warning:|note:|^ +[|~^]|^ +[0-9]+ \|" | tail -40
cp $O/arch/arm64/boot/Image /nord/out-ds/
echo "built $(cat $O/include/config/kernel.release)"
EOF
