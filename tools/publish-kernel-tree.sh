#!/bin/bash
# Make the kernel tree of the postmarketOS package: Linus' tag with kernel/base (avicii-mainline)
# and kernel/patches as commits, tagged, and push it to REMOTE, a fork of torvalds/linux (a fresh
# repository refuses the shallow history). The pmOS kernel package can then take the tag's tarball:
#   KERNEL_TREE=https://github.com/<user>/linux KERNEL_TREE_TAG=<tag> tools/gen-pmos-kernel.sh
# Usage: tools/publish-kernel-tree.sh REMOTE [TAG]   (REMOTE e.g. git@github.com:<user>/linux.git)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
REMOTE=${1:?remote URL of a fork of torvalds/linux}
BASE=$(sed -n 's/^TAG=\${KERNEL_TAG:-\(.*\)}$/\1/p' "$ROOT/kernel/build.sh")
TAG=${2:-sm7250-$BASE-$(date +%Y%m%d)}
W=${KTREE:-$HOME/linux-sm7250}
if [ ! -d "$W/.git" ]; then
	git init -q "$W"
	git -C "$W" remote add torvalds https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git
fi
git -C "$W" fetch -q --depth 1 torvalds "refs/tags/$BASE:refs/tags/$BASE"
git -C "$W" checkout -q -B sm7250 "$BASE"
git -C "$W" am -q "$ROOT"/kernel/base/*.patch "$ROOT"/kernel/patches/*.patch
git -C "$W" tag -f "$TAG"
echo "$(git -C "$W" rev-list --count "$BASE"..sm7250) commits on $BASE, tagged $TAG"
git -C "$W" push "$REMOTE" sm7250 "refs/tags/$TAG"
