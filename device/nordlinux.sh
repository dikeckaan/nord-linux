#!/system/bin/sh
# nordlinux - Ubuntu chroot manager for OnePlus Nord (avicii), runs as root on Android.
# Usage: nordlinux {create TARBALL|mount|enter [cmd...]|start|stop|umount|status}
#
# The rootfs is a plain directory on /data. /data is mounted nosuid,nodev, so the
# directory is bind-mounted onto itself and remounted suid,dev (sudo needs suid).
# (Loop images do not work on this kernel: every read from a loop device fails with EIO.)

BASE=/data/local/nordlinux
MNT=$BASE/rootfs
SSH_PORT=${SSH_PORT:-2222}
PATH_IN='/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin'

die() { echo "nordlinux: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root (su --mount-master -c nordlinux ...)"

is_mounted() { grep -q " $1 " /proc/mounts; }

do_create() {
    tarball=$1
    [ -f "$tarball" ] || die "usage: create TARBALL"
    [ -e "$MNT/usr" ] && die "$MNT already has a rootfs"
    mkdir -p "$MNT"
    echo "extracting $tarball..."
    tar -xpzf "$tarball" -C "$MNT" || die "extract failed"
    echo "rootfs ready"
}

do_mount() {
    [ -x "$MNT/bin/bash" ] || die "no rootfs, run create first"
    if ! is_mounted "$MNT"; then
        mount --bind "$MNT" "$MNT" && mount -o remount,bind,suid,dev "$MNT" || die "bind remount failed"
    fi
    for d in dev dev/pts proc sys; do
        is_mounted "$MNT/$d" || mount --bind "/$d" "$MNT/$d"
    done
    mkdir -p "$MNT/dev/shm" "$MNT/tmp" "$MNT/sdcard" "$MNT/run"
    is_mounted "$MNT/dev/shm" || mount -t tmpfs -o mode=1777,size=256m tmpfs "$MNT/dev/shm"
    is_mounted "$MNT/tmp"     || mount -t tmpfs -o mode=1777 tmpfs "$MNT/tmp"
    is_mounted "$MNT/run"     || mount -t tmpfs -o mode=755 tmpfs "$MNT/run"
    is_mounted "$MNT/sdcard"  || mount --bind /storage/emulated/0 "$MNT/sdcard" 2>/dev/null
    # /dev/fd links, Android lacks some of them
    [ -e /dev/fd ] || ln -s /proc/self/fd /dev/fd
    # DNS: Android has no resolv.conf; keep a static one
    rm -f "$MNT/etc/resolv.conf"
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$MNT/etc/resolv.conf"
}

do_enter() {
    do_mount
    if [ $# -gt 0 ]; then
        exec chroot "$MNT" /usr/bin/env -i HOME=/root TERM="${TERM:-xterm-256color}" PATH="$PATH_IN" LANG=C.UTF-8 /bin/bash -lc "$*"
    fi
    exec chroot "$MNT" /usr/bin/env -i HOME=/root TERM="${TERM:-xterm-256color}" PATH="$PATH_IN" LANG=C.UTF-8 /bin/bash -l
}

do_start() {
    do_mount
    chroot "$MNT" /usr/bin/env -i PATH="$PATH_IN" /bin/sh -c "
        mkdir -p /run/sshd
        [ -x /etc/nordlinux/rc.local ] && /etc/nordlinux/rc.local
        pgrep -x sshd >/dev/null || /usr/sbin/sshd -p $SSH_PORT
    " && echo "sshd on port $SSH_PORT"
}

do_stop() {
    # kill every process whose root is inside the chroot
    for p in /proc/[0-9]*; do
        r=$(readlink "$p/root" 2>/dev/null) || continue
        [ "$r" = "$MNT" ] && kill "${p#/proc/}" 2>/dev/null
    done
    sleep 1
    for p in /proc/[0-9]*; do
        r=$(readlink "$p/root" 2>/dev/null) || continue
        [ "$r" = "$MNT" ] && kill -9 "${p#/proc/}" 2>/dev/null
    done
}

do_umount() {
    do_stop
    for d in sdcard run tmp dev/shm dev/pts dev proc sys; do
        is_mounted "$MNT/$d" && umount -l "$MNT/$d"
    done
    is_mounted "$MNT" && umount -l "$MNT"
    echo "unmounted"
}

do_status() {
    is_mounted "$MNT" && echo "mounted: $MNT" || echo "not mounted"
    n=0
    for p in /proc/[0-9]*; do
        [ "$(readlink "$p/root" 2>/dev/null)" = "$MNT" ] && n=$((n+1))
    done
    echo "processes in chroot: $n"
    df -h "$MNT" 2>/dev/null | tail -1
}

cmd=$1; [ $# -gt 0 ] && shift
case "$cmd" in
    create) do_create "$@" ;;
    mount)  do_mount ;;
    enter)  do_enter "$@" ;;
    start)  do_start ;;
    stop)   do_stop ;;
    umount) do_umount ;;
    status) do_status ;;
    *) echo "usage: nordlinux {create TARBALL|mount|enter [cmd]|start|stop|umount|status}"; exit 1 ;;
esac
