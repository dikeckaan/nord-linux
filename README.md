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
| Display | kept off on purpose (panel output not finished) |
| KVM | not available: Qualcomm's hypervisor keeps EL2 (`kvm: HYP mode not available`) |
| Docker | kernel config ready (`kernel/config/nord-containers.config`), rootfs not done yet |

Known issues: dual SIM (only the primary-session card is powered, see `initramfs/init`); the
default data subscription (DDS) is stored by the modem and set from Android; the modem
sometimes takes ~70 s to publish its services; the clock starts in 1970 until NTP runs.

## Layout

- `kernel/build.sh` – builds the kernel in Docker (`nord-kbuild` image, `nord-ksrc` volume)
- `kernel/patches/` – our kernel patches (IPA for SM7250)
- `kernel/config/` – config fragments on top of upstream avicii configs
- `kernel/mkboot.sh` – Alpine bring-up initramfs + boot.img (`kernel/out/nord-boot.img`)
- `kernel/initramfs/` – init, `nord-sim`, `nord-data`, `rebootto`
- `kernel/flash-live.sh` – write a new image to `boot_a` from a running nord-linux
- `kernel/nsh` – run a command on the phone over SSH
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
```

Back to Android: `kernel/nsh rebootto bootloader`, then `fastboot set_active b && fastboot reboot`.
