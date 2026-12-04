# pmaports merge request: OnePlus Nord (oneplus-avicii)

Branch `oneplus-avicii` of `third_party/pmaports` (two commits on `main`):

- `linux-postmarketos-qcom-sm7250: new aport`
- `oneplus-avicii: new device (OnePlus Nord)`

## Sending it

1. Fork pmaports on <https://gitlab.nura.eco/nura/pmaports> (formerly gitlab.postmarketos.org) (once).
2. Push the branch to the fork:

       cd third_party/pmaports
       git remote add fork git@gitlab.nura.eco:<user>/pmaports.git
       git push fork oneplus-avicii

3. Open the merge request against `nura/pmaports` `main` with the title and description
   below, and the label `device-testing`.
4. Create the wiki page `OnePlus Nord (oneplus-avicii)` from `wiki.mediawiki` and put the merge
   request number in its "See also".

If a reviewer asks for a kernel tree instead of the patch files: fork torvalds/linux, run
`tools/publish-kernel-tree.sh git@github.com:<user>/linux.git`, then
`KERNEL_TREE=https://github.com/<user>/linux KERNEL_TREE_TAG=<tag> tools/gen-pmos-kernel.sh` and
`tools/pmos-build.sh` (new checksums), and copy the package over again.

## Title

    oneplus-avicii: new device (OnePlus Nord)

## Description

    This adds the OnePlus Nord (avicii, Snapdragon 765G / SM7250) to testing, with a mainline
    kernel package for SM7250.

    Kernel: Linux 7.4-rc5 with the SM7250 and avicii support of avicii-mainline
    (https://github.com/lazybrar/avicii-mainline) and the patches of
    https://github.com/dikeckaan/nord-linux (display DSC, IPA for mobile data, q6voice call
    audio, the four cameras, Bluetooth, NFC). Built with LLVM, passes
    `pmbootstrap kconfig check` with the community options.

    Firmware comes from the phone's own partitions through msm-firmware-loader; nothing from
    Android is packaged. A small unit links the Wi-Fi board file from persist, which
    msm-firmware-loader does not handle.

    Tested on the phone with this image (Phosh, systemd): Phosh, Wi-Fi, Bluetooth, mobile data,
    the sound card, the battery gauge, iio-sensor-proxy and the four cameras through libcamera's
    software ISP. Calls, SMS, audio playback, touch and 90 Hz were tested with the same kernel and
    device scripts on an Ubuntu image. Not working: video decoding (Venus), fingerprint.

    Local checks: the pmaports pytest suite passes (17/17), apkbuild-lint passes (with the allowed
    pmb: options), kconfig check passes.

    Wiki page: will be created at "OnePlus Nord (oneplus-avicii)".
