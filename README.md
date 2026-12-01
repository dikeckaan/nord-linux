# nord-linux

Linux on the OnePlus Nord (avicii, SM7250). Goal: postmarketOS, Ubuntu desktop and Ubuntu
mobile images on one mainline kernel with Docker support. Android stays on slot b; Linux boots
from slot a.

## Status (mainline 7.3-rc7 + lazybrar/avicii-mainline + patches here)

| | |
|---|---|
| Boot, 8 CPUs, 7.3 GB RAM, UFS | works |
| USB networking (NCM, 172.16.42.1) + ACM serial, SSH | works |
| Wi-Fi (WCN3990 via ath10k_snoc, firmware from the phone's own partitions) | works |
| Modem: registration (LTE + 5G NSA), ModemManager over QRTR | works |
| Mobile data (IPA v4.7 + rmnet/QMAP, `nord-data`) | works (~100 Mbit/s measured) |
| Display (AMS644VK04, DSI command mode + DSC) | works: text console on the panel; power key short press toggles, off after 3 min idle (`nord-screen`) |
| KVM | not available: Qualcomm's hypervisor keeps EL2 (`kvm: HYP mode not available`) |
| Ubuntu 26.04.1 on `nordroot` (64 GB carved off userdata), systemd, NetworkManager | works |
| Docker (overlayfs, cgroup v2), zram swap | works |

Known issues: dual SIM (only the primary-session card is powered, see `initramfs/init`); the
default data subscription (DDS) is stored by the modem and set from Android; the modem
stalls on some boots before it asks for anything (its watchdog would kill it after ~65 s), so
`nord-modem` restarts it when its UIM service is not up 20 s after start: mobile data and Wi-Fi
can take up to ~80 s after boot. The clock starts in 1970 until NTP runs.

## Display

The panel decoded only the first DSC slice of every 144 lines under mainline (garbage stripes),
whatever the PPS, slice height, link rate or DSC encoder count. The fix came from the downstream
4.19 kernel used as a reference (`kernel/build-ds.sh` builds it with /dev/mem and debugfs):
its display registers were identical to mainline, but OnePlus' `dsi_cmd_log_switch` showed that,
after display on, it sends the PPS again as a standard PPS packet and then cycles display off/on.
`kernel/patches/0003` does the same (plus DCS long writes and the 832 Mbps link),
`0004` takes over the downstream tear-check sync height.

Tools for this kind of work: `tools/regdump` (display registers via /dev/mem, static) and
`nord-regdump`/`nord-poke`/`nord-pattern`/`nord-paneltest` on the phone. Mainline boots need
`dtbo_a` erased; the downstream kernel needs it (a copy of `dtbo_b`).

## Internal storage

Android's userdata (f2fs, metadata-encrypted) was shrunk live from Android with `tools/f2fs-shrink`
(F2FS_IOC_RESIZE_FS), then `tools/gpt-userdata` moved only userdata's end in both GPT copies and
added `nordroot` (sda17, ext4) behind it. Every other partition is unchanged. The original GPT is
in `backup/gpt/`.

## Boot flow

`boot_a` holds the kernel and the Alpine bring-up initramfs. Its `init` brings up USB networking
and then `switch_root`s into the system on the `nordroot` partition (systemd). If that is missing or
broken (no `/lib/systemd/systemd`), or with `nord.rescue` on the cmdline, it stays in the initramfs
with SSH/telnet on 172.16.42.1 and its own modem stack.

`rootfs/overlay/` is what we add to Ubuntu: firmware mounts from the phone's partitions
(`nord-firmware`), modem start + SIM binding (`nord-modem`, `nord-sim`), USB networking
(`nord-usb`), the screen/power key service (`nord-screen`), NetworkManager config and a mobile
data connection (APN `internet`). Wi-Fi profiles with passwords live only on the phone.
Kernel modules ship as `usr/lib/modules` (Ubuntu is usrmerged: never extract a `lib/` tree at `/`).

## Layout

- `kernel/build.sh` – builds the kernel in Docker (`nord-kbuild` image, `nord-ksrc` volume)
- `kernel/patches/` – our kernel patches (IPA for SM7250)
- `kernel/config/` – config fragments on top of upstream avicii configs
- `kernel/mkboot.sh` – Alpine bring-up initramfs + boot.img (`kernel/out/nord-boot.img`)
- `kernel/initramfs/` – init, `nord-sim`, `nord-data`, `rebootto`
- `kernel/flash-live.sh` – write a new image to `boot_a` from a running nord-linux
- `kernel/nsh` – run a command on the phone over SSH
- `rootfs/overlay/` – files added to the Ubuntu root (firmware blobs not in git)
- `tools/` – `gpt-userdata`, `f2fs-shrink` (static aarch64 builds in `tools/bin/`)
- `device/` – Android-side Ubuntu chroot (first stage, still usable)

Not in git: `backup/` (full partition dump incl. EFS/IMEI), `firmware/` (vendor firmware pulled
from Android), `cache/`, `kernel/out/`, `third_party/`.

## Build and flash

```sh
docker build -t nord-kbuild kernel
kernel/build.sh && kernel/mkboot.sh
# first time, from fastboot: erase dtbo_a once, flash boot_a, select slot a
fastboot erase dtbo_a && fastboot flash boot_a kernel/out/nord-boot.img && fastboot set_active a && fastboot reboot
# later, from a running nord-linux:
kernel/flash-live.sh
# modules to the Ubuntu root
kernel/nsh 'tar -C / -xzf -' < kernel/out/modules.tar.gz
```

Back to Android: `kernel/nsh rebootto bootloader`, then `fastboot set_active b && fastboot reboot`.
