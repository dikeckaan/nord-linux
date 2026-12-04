# Venus (video decoder/encoder) on the Nord: state of the investigation

2026-12-04, kernel 7.4-rc5 with lazybrar's `qcom,sm7250-venus` support (VPU IRIS1, 2 pipes, HFI 4xx;
the same values as the downstream `lito_data` of techpack/video `msm_vidc_platform.c`).

What happens:

1. At boot Venus probes at ~6 s, before `nord-firmware` has set the firmware path, so
   `qcom/sm7250/oneplus/avicii/venus.mdt` is not found (-2) and the probe gives up. A probe after
   the firmware is in place (`echo aa00000.video-codec > /sys/bus/platform/drivers/qcom-venus/bind`)
   gets further. `nord-firmware` should rebind Venus once the firmware is there.
2. With the firmware the core boots and answers the system init: the image version comes back
   (`VenusLow : error reading F/W version` only means its string, `14:VIDEO.IR...`, is not one of
   the formats `hfi_msgs.c` parses; harmless).
3. The power collapse at the end of probe then waits for the CPU WFI bit and the idle bit (30) of
   `CPU_CS_SCIACMDARG0` and times out: `wait for cpu and video core idle fail (-110)`, probe fails.

Downstream (`techpack/video/msm/vidc`, `hfi_common.c`, `iris1_ops`) treats IRIS1 like the common
(AR50/4xx) Venus, plus `__setup_ucregion_memory_map_iris1` (it also points the DSP queue table and
UC region, `CPU_CS_VMIMSG`/`VMIMSGAG0`/`VMIMSGAG1`, at the CPU queues) and
`__clock_config_on_enable_iris1` (`WRAPPER_CPU_CGC_DIS`/`WRAPPER_CPU_CLOCK_CONFIG` = 0, which the
mainline reg preset of sm7250 already does). Its `__prepare_pc_common` does not fail when the core
is not idle: it logs "Skipping PC, wfi status not set" and keeps the core powered.

Tried: `venus-iris1-dsp-queue.patch` (the DSP queue registers). The core still does not report
idle (-110). Reprobing Venus in the same boot after failed probes crashed in
`__of_attach_node_sysfs` (the decoder/encoder nodes of the earlier probe), and the phone rebooted
once in these tests: test Venus changes only with a fresh boot.

Next to try:

- read `WRAPPER_CPU_STATUS` and `CPU_CS_SCIACMDARG0` when the wait fails, to see which of the two
  bits is missing;
- for IRIS1, skip the power collapse when the core is not idle, like downstream, instead of failing
  the probe (needs care with the runtime PM state);
- check whether the firmware needs the idle indicator property (`venus_sys_set_idle_message`) sent
  differently for IRIS1.
