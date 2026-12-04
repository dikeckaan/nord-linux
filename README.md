# nord-linux

Mainline Linux (7.4) and Ubuntu 26.04 with the Phosh mobile shell on the **OnePlus Nord**
(`avicii`, Snapdragon 765G / SM7250). Android stays installed on slot b; Linux boots from slot a.

> **Status: experimental, for developers.** There is no installable image yet: you build the
> kernel and boot image from this repo and bring your own Ubuntu root filesystem (see below).
> Installing it involves shrinking Android's userdata partition and erasing `dtbo_a`. Take a
> full backup first and be ready to recover with the MSM download tool.

## postmarketOS: unofficial, on purpose

This port was written together with an AI coding assistant (Claude); the commits say so. Nura
(postmarketOS) forbids "contributions fully or in part created by generative AI tools"
([AI policy](https://docs.nura.eco/policies-and-processes/development/ai-policy.html)). I do not
agree with that rule, and in protest I am **not** sending this port to pmaports. The packages
(`ports/postmarketos`), a ready image and the instructions are published here instead,
unofficially. Who exactly is this posing for? :) The code is open: it was tested on the phone,
anyone can review it, use it, or take it upstream on their own terms.

## postmarketOS image (unofficial)

Phosh on postmarketOS (Nura edge, systemd) with the kernel and device packages of `ports/postmarketos`,
from the [releases](https://github.com/dikeckaan/nord-linux/releases). It was tested on the phone
booted with `fastboot boot` and the root image loaded from a file; flashing it as below is the
standard postmarketOS layout but was not tried end to end yet. It erases Android's userdata.

    zstd -d oneplus-avicii-root.img.zst
    fastboot erase dtbo                      # the mainline kernel brings its own device tree
    fastboot flash boot boot.img
    fastboot flash userdata oneplus-avicii-root.img
    fastboot reboot

`boot` and `dtbo` are those of the active slot; back up both first. If Android is installed on the
other slot, `fastboot set_active` to it brings Android back (its boot and dtbo are untouched).
User `user`, password `147147`: change it (`passwd`) on the first login.

## What works

| Area | Status |
|---|---|
| Display (AMS644VK04, DSI command mode + DSC), 60 and 90 Hz, brightness, power key on/off | works; 90 Hz by default (`phoc.ini`), switchable at run time in Settings → Displays or with `wlr-randr` (measured: 90 and 60 frames a second) with phoc rebuilt by `tools/build-phoc.sh` (it applied only the preferred mode a client picked) |
| Touch (Goodix GT9886) | works |
| GPU (Adreno 620, Mesa freedreno), Phosh/phoc with GPU rendering | works |
| Wi-Fi (WCN3990, ath10k_snoc) | works; after an idle second the first frame waits for the next beacon (about 103 ms, both directions) and downloads reach a third of another client on the same AP. Android (qcacld, same firmware and AP) does not show it. Ruled out on Linux: power save, the firmware's idle_ps and QPower, U-APSD, background scans, CPU load |
| Bluetooth (WCN3991) | works (in-band sleep off, see patch 0012) |
| Modem: SIM, LTE/5G NSA registration, ModemManager over QRTR | works |
| Mobile data (IPA v4.7, rmnet) | works, also next to the VoLTE bearer (needs 81voltd rebuilt with `tools/build-81voltd.sh`: it pins the IMS bearer to the modem's `ims` profile, otherwise both calls land on the default profile and the second fails with `call-already-present`) |
| Calls | work: earpiece (default) or loudspeaker, and the microphone, through the QDSP6 voice services (q6voice, `nord-callaudio`); the call screen's speaker and mute buttons go through `nord-callaudio-dbus` (in place of callaudiod); the earpiece sounds a little crackly |
| VoLTE (IMS) | registers (voice, SMS and video services on Vodafone TR) through `81voltd`, which serves the modem's IMS data service and brings up the `ims` bearer through ModemManager. Needs ModemManager with the upstream netlink fix (`tools/build-modemmanager.sh`: 1.25.95 crashes on the second multiplexed bearer) |
| SMS | via ModemManager / Chatty |
| GPS (modem GNSS through ModemManager, geoclue) | works (fix in ~90 s by a window) |
| Sensors: accelerometer, light, proximity, compass (Qualcomm Sensor Core via hexagonrpcd + libssc) | work; auto-rotate works |
| NFC (NXP PN553, nxp-nci) | detects tags (kernel NFC; Ubuntu has no neard) |
| Speaker (TFA9874) | works; the amplifier stage only runs while a stream plays, so PipeWire's device probing no longer clicks (patch 0029) |
| Microphones (digital mics, captured through the LPASS VA macro) | work; PipeWire "Internal Microphone" (gain not tuned yet) |
| Vibration (AW8697), alert slider, volume keys | work |
| Battery gauge and charging | works; charging at 500 mA (the hardware JEITA soft limits are off, as in the vendor kernel, and charging stops outside 0-45 °C by the gauge, patch 0030); no fast charging |
| Modem firmware crash recovery | the modem restarts by itself (~7 s), Wi-Fi reconnects (patch 0017, `nord-modem-guard`) |
| Recovery: rescue system in `recovery_a` with SSH over USB | works |
| Docker (cgroup v2, overlayfs) | works |

## What does not work (yet)

| Area | Status |
|---|---|
| Earpiece (WCD9380 EAR over SoundWire) | works (PipeWire route "Earpiece", and calls); the EAR PA scale runs from +6 dB (0) down to -18 dB (16) |
| Cameras | four work through libcamera's simple pipeline and software ISP, and PipeWire offers them to apps (GNOME Snapshot) as Back Camera (Main), (Ultrawide), (Macro) and Front Camera: rear ultrawide (Hynix HI846, mainline driver, patches 0034-0036), main (Sony IMX586 over C-PHY: camss C-PHY on SM7250, patches 0037/0041, DT 0040), front (Sony IMX616, DT 0038) and macro (GalaxyCore GC5035, the ChromeOS driver ported, patches 0042-0045; 2592x1944 @20 fps, checked with the sensor's colour bars, not colour calibrated). The Sony driver (`sony-fw-sensor`, 0039) carries no register settings: `nord-camera-fw` builds them on the phone from its own vendor partition (`/usr/lib/firmware/qcom/sm7250/oneplus/avicii/imx*.bin`, see below). Binned modes only (IMX586 4000x3000 @30, 2000x1500 @60; IMX616 3280x2464 @30, 1640x1232 @60), no autofocus. The main, ultrawide and front cameras are colour calibrated (`hi846.yaml`, `imx586.yaml`, `imx616.yaml`: measured against a display, white and grey come out neutral) with libcamera rebuilt by `tools/build-libcamera.sh` (its CPU ISP scaled the black level by the white balance gains: magenta cast); the depth sensor (GC2375 or OV02B10) is not described yet |
| Fingerprint (Goodix, behind TrustZone) | not possible on mainline: the sensor is only reachable from a QSEE trusted app |
| Suspend (s2idle) | disabled: a GPU job submitted while tasks freeze hangs the GPU |
| Modem first boot after power-on | stalls now and then; `nord-modem` restarts it (adds 25 s per try). Stopping a stalled modem after the interconnects forced `sync_state` hangs the SoC, so that is delayed to ~316 s (`deferred_probe_timeout=300`) and `nord-modem` makes no stop after 290 s (in 6 test boots: 3 stalled, up to 4 tries) |
| Modem restart after the first 25 s of a boot | used to hang the SoC (the TrustZone shutdown ran without the proxy votes once `sync_state` had dropped the boot-time ones); fixed by patch 0028. Stopping and restarting a running modem two minutes into a boot, with Wi-Fi up, works. A stalled modem must be stopped before the forced `sync_state` (see above). ModemManager may need a restart after a manual modem restart (`nord-modem-guard` does that after a crash) |
| Hardware video decoding (venus) | does not probe. The firmware (VIDEO.IR.1.2) boots and answers SYS_INIT, then stops answering commands, so power collapse and buffer allocation time out |
| KVM | not possible: Qualcomm's hypervisor keeps EL2 |
| Idle power | about 60 mA with the screen off (short measurement); no suspend, so far from Android |

## How it boots

`boot_a` holds the kernel, the device tree and a small Alpine initramfs. Its `init` brings up
USB networking (NCM, the phone is 172.16.42.1) and `switch_root`s into the Ubuntu system on a
`nordroot` ext4 partition carved off userdata. With `nord.rescue` on the command line, or when
`nordroot` is missing, it stays in the initramfs with SSH. The same image with `nord.rescue` is
written to `recovery_a`, which the bootloader starts after crashes.

Firmware is never copied into the repo or the root filesystem: `nord-firmware` mounts the
phone's own `modem`, `dsp`, `persist` and `bluetooth` partitions read-only and points the kernel
and the Qualcomm daemons at them.

## Repository layout

- `kernel/build.sh` – builds the kernel in Docker (`nord-kbuild` image, `nord-ksrc` volume) on
  top of torvalds' tree plus [lazybrar/avicii-mainline](https://github.com/lazybrar/avicii-mainline)
- `kernel/patches/` – our kernel patches (each with a description of the problem it fixes)
- `kernel/config/` – config fragments
- `kernel/mkboot.sh` – initramfs and `boot.img` (`kernel/out/nord-boot.img`), kernel command line
- `kernel/flash-live.sh`, `kernel/flash-recovery.sh` – write `boot_a` / `recovery_a` from a running system
- `kernel/initramfs/` – `init`, SIM/data helpers, `rebootto`
- `kernel/build-ds.sh` – the downstream 4.19 kernel, used as a reference for hardware bring-up
- `rootfs/overlay/` – everything added to Ubuntu: firmware mounts, modem bring-up and crash
  recovery, Bluetooth bring-up, sensors, Phosh/GDM config, power and logging settings
- `rootfs/patches/` – patches for Ubuntu packages (hexagonrpcd)
- `tools/` – `gpt-userdata`, `f2fs-shrink` (partitioning), `regdump`, `sahara-reset.py`, `lp-extents.py`
  (where the logical partitions sit in `super`, to mount Android's vendor read-only), `campower`
  (a module that powers a camera sensor from its DT node, for scanning the CCI bus)
  (reboots a phone stuck in Qualcomm crashdump), sensor package builds, idle/battery reports
- `device/` – first-stage scripts that set Ubuntu up in a chroot from Android

Not in git: partition backups, firmware pulled from the phone, build output.

Optional add-ons live in `private/<name>/`, each its own (private) repository, ignored here:
`kernel/build.sh` applies their `kernel/patches/` after ours and builds their `drivers/` as
out-of-tree modules into `modules.tar.gz`. The camera sensor drivers whose settings come from
the phone's vendor partition are kept that way.

## Building

Two firmware sets live only inside Android's `vendor` partition (the IPA and GPU zap shaders);
pull them from your own phone once, from Android with adb, before building the boot image:

```sh
mkdir -p firmware/vendor
for f in $(adb shell 'ls /vendor/firmware/ipa_fws.* /vendor/firmware/a620_zap.*'); do
	adb pull "$f" firmware/vendor/
done
```

Everything else (modem, Wi-Fi board data, Bluetooth, DSP and sensor files) is used straight from
the phone's partitions at runtime; the Adreno microcode comes from linux-firmware.

The camera sensor settings are not in this repository either: the Sony sensor driver
(`sony-fw-sensor`) loads its register lists from a firmware file, and `nord-camera-fw` (a boot
service) makes that file on the phone from Android's camera module files on the vendor partition
(`tools/camera/sensor-fw.py`, `tools/camera/chromatix-regs.py` read the CamX format). Run
`nord-camera-fw --force` to rebuild it.

```sh
docker build -t nord-kbuild kernel
kernel/build.sh && kernel/mkboot.sh
```

## Installing (outline)

1. Unlock the bootloader and back up every partition (`dd` from a rooted Android, or EDL).
2. Make room for Linux: shrink userdata with `tools/f2fs-shrink` from Android, then add a
   `nordroot` partition with `tools/gpt-userdata` (only userdata's end moves; both GPT copies
   are rewritten).
3. Create an Ubuntu 26.04 arm64 root on `nordroot` (`device/` has the chroot scripts we used),
   install Phosh, GDM, ModemManager (rebuilt with `tools/build-modemmanager.sh`), 81voltd (rebuilt with `tools/build-81voltd.sh`), libcamera (rebuilt with `tools/build-libcamera.sh`), phoc (rebuilt with `tools/build-phoc.sh`), NetworkManager, hexagonrpcd and the packages from
   `tools/build-sensors.sh`, and copy `rootfs/overlay/` over it.
4. From fastboot: `fastboot erase dtbo_a && fastboot flash boot_a kernel/out/nord-boot.img && fastboot set_active a && fastboot reboot`.
5. Later updates from the running system: `kernel/flash-live.sh`, modules with
   `kernel/nsh 'tar -C / -xzf -' < kernel/out/modules.tar.gz`.

Back to Android: `fastboot set_active b && fastboot reboot`.

## Credits

- [lazybrar/avicii-mainline](https://github.com/lazybrar/avicii-mainline) – the mainline device tree and patches this builds on
- The Linux kernel and linux-msm communities (ath10k, qcom remoteproc/QRTR, IPA, msm DRM)
- postmarketOS, Mobian and the Phosh, ModemManager, hexagonrpcd and libssc developers
- sreeshankark/android_kernel_oneplus_avicii – the downstream kernel used as a hardware reference

## License

Kernel patches are GPL-2.0, like the kernel. Everything else in this repository is GPL-2.0-only
unless a file says otherwise.
