# nikel kernel overlay

Kernel changes for the **Xiaomi Redmi Note 4 MTK (nikel, MT6797 Helio X20)**,
used by the unofficial LineageOS 15.1 port.

This is not a full kernel. It is an *overlay* for SHIFTPHONES' open MT6797
Oreo kernel:

- **Base:** [SHIFTPHONES/android_kernel_shift_mt6797](https://github.com/SHIFTPHONES/android_kernel_shift_mt6797),
  branch `shift-8.0-mtk` (Linux 3.18)
- **This repository:** nikel's device tree and defconfig, nikel drivers, and
  numbered patches, mostly to SHIFT's existing files

The build-tools repository (`nikel_setup_and_build.sh`) clones SHIFT's kernel,
copies `kernel/` over it, applies the patches in order and builds
`Image.gz-dtb`. Each patch is applied only once: on later runs, a patch that is
already in the tree is detected and skipped.

## Layout

| Path | What it is |
|---|---|
| `kernel/` | new files, copied into the kernel tree at the same paths |
| `0001-…patch` … `0026-…patch` | numbered changes, applied at the tree root with `git apply`, in order. Most patch SHIFT's existing files; 0016/0017/0019 patch the overlay's own `nikel.dts`, 0020 the overlay defconfig, 0021 the overlay Tianma driver and 0022 the overlay touch driver, so on a tree that already carries the final overlay files those are detected as already applied and skipped |
| `nikel_defconfig.changes.md` | every config difference from SHIFT's `SHIFT5me_defconfig`, and why |
| `README-panel.md` | notes on the display panel driver |
| `nikel-cw2015-profile.md` | backup of the battery gauge profile read from a working nikel |
| `tools/` | scripts used to derive parts of the overlay from the stock firmware (device tree conversion, I2C map, panel init tables, defconfig) |

## New files (`kernel/`)

| File(s) | Purpose |
|---|---|
| `arch/arm64/boot/dts/nikel.dts` | nikel board description: pins, supplies, I2C devices, built on SHIFT's MT6797 base |
| `arch/arm64/configs/nikel_defconfig` | kernel configuration (Trustonic TEE, nikel drivers, SHIFT-only parts off) |
| `include/linux/rtpm_prio.h` | MediaTek RT-priority constants (from Xiaomi's released nikel source); the Goodix GT9xx touch thread sets its RT priority to `RTPM_PRIO_TPD` |
| `drivers/misc/mediatek/lcm/nt35532_fhd_boe_vdo_lcm/` | BOE NT35532 FHD panel, from the stock kernel (the 20261206 ROM shipped only this one); registered together with the Tianma driver by patch 0001 |
| `drivers/misc/mediatek/lcm/nt35596_fhd_tianma_phantom/` | Tianma NT35596 1080p panel; the `nt35596_fhd_tianma_phantom_2` board revision is registered as an alias by patch 0021 |
| `drivers/input/touchscreen/mediatek/ft5346/` | stock Xiaomi FocalTech FT5346 driver (core, ctl, ex_fun, flash, gesture + firmware tables) — this is what the kernel builds; patch 0022 reworks its suspend/resume (touch went sticky/garbled after lock/unlock, issue #3) |
| `drivers/input/touchscreen/mediatek/Makefile` | replaces SHIFT's touchscreen Makefile: builds `ft5346/` instead of SHIFT's `ft5x0x/` |
| `drivers/input/touchscreen/mediatek/ft5x0x/nikel_ft5346.c` | the earlier read-only FT5346 driver, kept for reference but no longer compiled (its line in the `ft5x0x` Makefile is disabled) |
| `drivers/misc/mediatek/power/mt6797/bq24296*` | BQ24296 charger (4.4 V, JEITA) |
| `drivers/misc/mediatek/power/mt6797/nikel_cw2015.c` | CW2015 fuel gauge, read-only |
| `drivers/misc/mediatek/sensors-1.0/…/bmi160*-i2c` | BMI160 accelerometer/gyroscope over I2C |
| `drivers/misc/mediatek/sensors-1.0/alsps/ltr579` | LTR-579 light and proximity |
| `drivers/misc/mediatek/sensors-1.0/magnetometer/yas537` | YAS537 compass, ported from mainline `yamaha-yas530` |
| `drivers/leds/leds-nikel-button.c` | capacitive key backlight |
| `drivers/misc/mediatek/cmdq/v2/cmdq_mdp_meta.{c,h}` | newer MDP command-queue ioctls (video colour conversion, scaling, rotation) |
| `drivers/input/misc/nikel_fpc_irq.c` | FPC1145 fingerprint sensor interrupt, reset and SPI clock for the TEE |
| `drivers/misc/mediatek/imgsensor/src/mt6797/camera_project/nikel/` | camera power sequence, S5K3L8 main and S5K5E8YX front sensor drivers |
| `fs/exfat/` | Samsung exFAT driver (3.18-adapted), registered as `sdfat` because MTK's vold mounts exFAT under that name; hooked into `fs/Kconfig` + `fs/Makefile` by patch 0020 |

## Patches

| Patch | What it changes |
|---|---|
| `0001-lcm-register-nt35596-tianma-nikel` | registers the nikel panel drivers in SHIFT's LCM list: BOE (`nt35532_fhd_boe_vdo_lcm`) + Tianma (`nt35596_fhd_tianma_phantom`, with the `_2` board revision extern); LK picks the matching one at boot |
| `0002-nikel-cw2015-battery-percentage` | battery percentage from the CW2015 gauge, with fallback to the PMIC gauge |
| `0003-nikel-disp-abi-for-shift-hwcomposer` | display ioctl layout expected by SHIFT's Oreo hwcomposer |
| `0004-nikel-speaker-amp` | speaker amplifier enable pin |
| `0005-nikel-ccci-drv-ver` | modem driver version flag needed by the Oreo modem init |
| `0006-nikel-bmi160-i2c-hooks` | Kconfig/Makefile hooks for the BMI160 drivers |
| `0007-nikel-ltr579-hooks` | hooks for the LTR-579 driver |
| `0008-nikel-yas537-hooks` | hooks for the YAS537 driver |
| `0009-nikel-headers-install-autoconf` | lets `make headers_install` work (needed for LineageOS 16) |
| `0010-nikel-button-backlight-hooks` | hooks for the key backlight driver |
| `0011-nikel-cmdq-op-meta-ioctls` | wires the new CMDQ ioctls into the command-queue driver |
| `0012-nikel-fpc-irq-hooks` | hooks for the fingerprint interrupt driver |
| `0013-nikel-camera-sensor-list-order` | sensor list order that matches SHIFT's camera HAL slots |
| `0014-nikel-main-af-dw9718` | main camera focus motor (DW9718, protocol from the stock kernel) |
| `0015-nikel-bmi160-reset-hw-offset` | clears the BMI160's stored hardware offset at probe (wrong accelerometer rest offset) |
| `0016-nikel-mag-direction-identity` | YAS537 axis identity in nikel.dts (the compass read 180° wrong) |
| `0017-nikel-fingerprint` | nikel.dts: disables the FPC1145 node (it claims GPIO86, conflicting with the Goodix IRQ) and wires the Goodix fingerprint node |
| `0018-nikel-kpd-volume-wake` | makes the keypad a wakeup source so the volume keys can wake the device from suspend |
| `0019-nikel-msdc1-insert-cfg` | microSD: msdc1 insert_cfg pinctrl + 50 MHz max-frequency (the card was not detected) |
| `0020-nikel-exfat` | hooks `fs/Kconfig` + `fs/Makefile` for the Samsung exFAT driver shipped in `kernel/fs/exfat/` (it registers as `sdfat` because MTK's vold mounts exFAT under that name); the `CONFIG_EXFAT_FS` / `CONFIG_NTFS_FS` lines are part of the shipped defconfig |
| `0021-nikel-tianma-phantom2-alias` | registers `nt35596_fhd_tianma_phantom_2` (second board revision of the same Tianma panel) as an alias |
| `0022-nikel-ft5346-touch-keep-powered` | FT5346 suspend/resume: keep the controller powered across suspend and replay the full probe init on resume, instead of power-cycling + writing a partial register set (sticky/garbled touch after lock/unlock; issue #3) |
| `0023-nikel-hps-four-little-core-floor` | hotplug strategy: floor the little cluster at the perf-service request, so PPM's one-core idle drops do not stall the UI/touch threads |
| `0024-nikel-mu3d-charger-detect` | MU3D USB: charger-type and VBUS detection fall back to standard-host + the PMIC chrdet bit when the smart-battery framework is off |
| `0025-nikel-goodix-gt9xx-second-source` | second-source touch for the Goodix GT915L IC of some stock units: enables SHIFT's `GT9XX_hotknot_phone/` driver (defconfig, all firmware/config write knobs off — it uses the factory config inside the IC), binds it to the `gt_cap_touch@5d` node instead of the FocalTech `cap_touch@38`, defines the panel-resolution fallback macros, guards one unused variable and renames three colliding globals so it links alongside ft5346; `include/linux/rtpm_prio.h` ships as a new file |
| `0026-nikel-fm-remove-atdev-sync-scan-check` | FM scan verdict: drop the hardcoded `ATDEV >= ATDC` sync check in `mt6631_soft_mute_tune`; the app now verifies every scan/seek candidate by measuring demodulated audio RMS, so this gate only made real stations (106.2 MHz) drop out on bad-metric days (BUGFIXES §39) |

## Status

**Working:**
- Display, touch and keys, key backlight
- Charging and battery percentage
- Wi-Fi, Bluetooth, GPS, FM
- Modem (2G)
- Audio including the speaker
- Sensors: accelerometer, gyroscope, light, proximity, compass
- IR blaster
- Video playback (MDP)
- Fingerprint (Goodix GF3258; the FPC1145 node is disabled — GPIO86 conflict)
- 3.5 mm headset jack detection (ACCDET on the AP EINT, GPIO92; the framework flag that consumes it ships in the ROM's device tree)
- Front and main camera, flash and torch

**Not working yet:**
- Main camera autofocus: the focus motor does not answer on I2C, most likely an unpowered supply
- Touch firmware upgrade: disabled on purpose — the Kconfig gate (`TOUCHSCREEN_MTK_FT5346` / `FT_AUTO_UPGRADE_SUPPORT`, `CUST_FTS_APK_DEBUG`) is not set in the defconfig, even though the stock FocalTech driver ships with firmware tables
- Atmel maXTouch MXT308U touch panels: the third stock touch IC has no driver — Xiaomi never released the `mxt308u` source (BUGFIXES §32)

**Compiled in, no such unit tested yet:**
- Goodix GT915L second-source touch (patch 0025): the stock kernel carries the same Goodix driver family, and FT5346 units show no regression (the Goodix probe fails cleanly at 0x5d and the FT5346 binds normally), but no GT915L unit has booted it yet — see BUGFIXES §32

## Safety

This overlay only builds a kernel; only the `boot` partition is ever replaced.
Never flash `preloader`, `lk`, the modem images, `tee`, `scp`, `nvram`,
`nvdata`, `nvcfg`, `proinfo` or `protect1/2`, and never use them from another
device.

## Credits

- SHIFTPHONES, for the open MT6797 kernel this builds on
- The Linux kernel `yamaha-yas530` driver (YAS537 support)
- MediaTek and the original driver authors, as noted in each file

## License

GPL-2.0, like the Linux kernel. See `LICENSE`.
