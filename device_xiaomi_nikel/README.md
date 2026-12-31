# Redmi-Note-4-nikel-on-Lineage-Os-15.1
This project aims at resurrecting a long forgotten phone with a very capable SOC.

# LineageOS 15.1 for Redmi Note 4 MTK (nikel)

Unofficial port of LineageOS 15.1 (Android 8.1) to the Xiaomi Redmi Note 4
MediaTek version (codename nikel, MT6797 Helio X20).

## Goal
A daily-usable Android 8.1 for nikel, built on SHIFTPHONES' open
MT6797 Oreo kernel, with nikel's own drivers ported on top.

## Status (V11)
Working:
- Display, touch, capacitive keys, notification LED
- Sound (speaker, headphones), microphone
- Wi-Fi, Bluetooth, charging, MTP, GPU
- SIM, network registration, 2G data, IMEI/baseband
- Rotation (BMI160), light sensor (LTR-579)
- Custom boot logo and boot animation

## Status (V12)
Working:
- Magnetometer now works , needs refinement.
- Proximity sensor.

## Status (V13)
Working:
- Magnetometer (YAS537): calibrates itself after a figure-8 motion,
  reads Earth's field correctly (~50 µT)
- The pressure sensor that SHIFT's sensor program reported is now hidden;
  the Redmi Note 4 has no barometer
- Light under the capacitive keys, and its settings
- IR Blaster now works.  

Note: after every reboot the compass needs one figure-8 motion before it is accurate.

## Status (V14)
Adds Fingerprint support, since the devices were shipped with multiple type of sensors. 
The rom only supports the FPC1145 sensor for now.

## Status (V15)
Video playback / MDP fixed.

## Status (V16)
- Fingerprint (FPC1145) works: enroll + unlock. 
Kernel driver nikel_fpc_irq, MIUI’s HAL behind a 2.1 wrapper.
Enrollment uses MIUI’s built-in token-check bypass until the hardware gatekeeper/keymaster are in use.
On every new reboot PIN or swipe need to be entered , next unlock will unlock by the fingerprint reader.

## Status (V17)
Camera, flash , Front Camera works.
Flash as Flashlight works.
No AutoFocus yet, in progress.
Fingerptint reader now survives Wipes and Reboots.

Not working yet: calls, 3G/LTE.

## Status (V18)
- Kernel now builds all three nikel LCMs and lets LK pick at boot:
  `nt35532_fhd_boe_vdo_lcm` (BOE), `nt35596_fhd_tianma_phantom` (Tianma)
  and the `nt35596_fhd_tianma_phantom_2` board revision. One kernel boots
  both panel families instead of panicking in `disp_lcm_probe`.
- FT5346 touch no longer loses reports after screen lock/unlock. Suspend
  now keeps the controller powered; resume re-enables the IRQ instead of
  power-cycling and partially re-initialising it. Verified on the BOEN
  FT5346 unit (fw T0.0): pattern unlock, tap, swipe/drag, 4-finger
  multi-touch and repeated screen-off/on cycles.
- Left capacitive key opens Recents (not Menu): `mtk-tpd.kl` is now shipped
  so key code 139 maps to APP_SWITCH for the `mtk-tpd` input device.
  See BUGFIXES §29 and §30.

Still to confirm by testers: FT5346 units with fw `T0.a` and Tianma-panel
FT5346 units; `nt35596_fhd_tianma_phantom_2` has no hardware test yet.

## Status (V19)
- 3.5 mm wired headset works (issue #5): detection, audio routing and
  the headset mic/remote keys. Two fixes stacked: the kernel now drives
  ACCDET through the AP EINT (GPIO92) like the stock MIUI kernel, instead
  of the PMIC EINT path inherited from SHIFT5me; and the framework
  overlay sets `config_useDevInputEventForAudioJack` so
  WiredAccessoryManager consumes ACCDET's input switch events instead of
  waiting for a nonexistent `/sys/class/switch/h2w` node.
  See BUGFIXES §31.

## Status (V20)
- Second-source touch: the Goodix GT9xx driver is compiled in alongside
  the FocalTech FT5346 one, for the Goodix GT915L touch IC of some stock
  units (they boot to the homescreen with dead touch on the 20261206
  ROM). Both drivers probe through the MTK TPD framework; the first one
  that answers on its I2C address claims the panel. All firmware/config
  write knobs stay off — the driver uses the factory config inside the
  IC. Verified as no-regression on the maintainer's FT5346 unit (kernel
  #55: the Goodix probe fails cleanly at 0x5d and the FT5346 binds with
  zero failed transfers); no GT915L unit has tested it yet. See
  BUGFIXES §32.
- Kernel cmdline now forwards `androidboot.opt_sim_count=2` (issue #4
  hygiene: MTK RIL reads the SIM slot count from there).
- Atmel maXTouch MXT308U (the third stock touch IC) remains unsupported;
  Xiaomi never released the `mxt308u` driver source. A dead-touch unit
  whose dmesg shows both probes failing (0x38 and 0x5d) is an Atmel
  unit by elimination — report it and the driver gets ported.

## Status (V21)
- IR blaster works. The consumer IR HAL is now built from source
  (consumerir/, `consumerir.mt6797` in device.mk) instead of the MIUI
  blob: our kernel's released mt_irtx driver streams write() buffers
  as a raw 1 us/bit baseband, so the HAL synthesises the carrier
  inside the marks (h bits on / h bits off per mark microsecond,
  h = round(1e6/(2f))); the blob sent raw duration-u32s, the format of
  the never-released bd54 driver, and produced garbage. The HAL also
  matches the Xiaomi consumerir_device_t ABI the ir@1.0-impl expects
  and returns 0 on success. Verified end to end against a Daikin AC
  (ON and OFF through the stock remote app). No kernel change.
  Replacing the HAL on a live system is not safe: ConsumerIrService
  caches its HIDL proxy, and a killed ir@1.0-service turns the next
  IR use into a system_server abort — reboot instead. See BUGFIXES
  section 33.

## Status (V22)
- Airplane mode no longer kills SIM 2. The stock MIUI mtkrild +
  ril-proxy cannot complete their flight-mode-exit bring-up on AOSP
  telephony: after any airplane-mode cycle the second radio's protocol
  stack never re-registers — the modem keeps requesting an attach-APN
  reset roughly every 110 ms (a URC the proxy cannot even forward on
  AOSP: mRadioIndicationMtk is NULL), and rild's DynamicSBP engine
  spins forever on "retry to query MCC/MNC". Stock MIUI survives
  because the MediaTek telephony framework answers those handshakes;
  Lineage has no counterpart, so SIM 2 stayed out of service until the
  next reboot. A cold start of the RIL stack never hits the broken
  path, so init.mt6797.rc now restarts ril-proxy and ril-daemon-mtk
  (in that order) exactly once when the modem reports leaving airplane
  mode (persist.radio.airplane_mode_on going 1 -> 0, actively
  maintained by mtkrild). Both SIMs re-register within about a minute.
  Restarting BOTH services is required: restarting rild alone leaves
  the warm proxy suppressing the radio-state update for SIM 1
  ("STATUS_KEY_REQUEST_RADIO_POWER = false not update to RILJ") and
  SIM 1 goes dark instead. See BUGFIXES section 34 for the full
  investigation, including every hypothesis tested live and rejected
  (apm_sim_not_pwdn, mtk_dsbp_support, flightmode.poweroffMD, and the
  attach-APN/data path).

## Status (V23)
- Miracast verified working, nothing changed for it. Tested as the
  source against a Windows 11 "Wireless Display" sink: discovery,
  P2P (sink as group owner), WFD/RTSP session, H.264 720p30 with AAC
  audio through the stock OMX.MTK.VIDEO.ENCODER.AVC blob, audio and
  video confirmed on the sink. The 3.5-minute session ended only when
  Windows tore it down on focus loss (Alt-Tab) — no spontaneous
  drops from the phone; one early peer-reset at 36 s was recovered
  by the framework retry. The `ro.mtk_wfd_support`/`wfd.*` props in
  system.prop are MTK-framework-era values, inert on AOSP — the
  AOSP wifi-display stack works as-is. Real smart-TV test pending.
  See BUGFIXES section 35.

## Status (V24)
- FM radio works end-to-end: the in-tree packages/apps/FMRadio app now
  builds (it ships its own libfmjni source in jni/fmr — the old "Later"
  note in device.mk was wrong) with the app patches in
  patches/packages/apps/FMRadio (frequency unit contract, RegisterNatives
  extras, hidden-API fallout) and /dev/fm chmod 0666 in init.mt6797.rc.
  Verified on the maintainer's unit through a platform-signed interim
  build (nikel-fmradio-interim.apk): power up, tune, auto-scan (16
  stations), seek, earphone audio, speaker toggle, favorites. Untested:
  RDS text display, FM recording, BT speaker path. The scan threshold
  misses some weak stations — tune manually and favorite. See BUGFIXES
  section 36.

## Status (V25)
- The 20261229 ROM bootlooped at the MI logo: nikel's LK keeps only ~100
  characters of the kernel command line, and the new opt_sim_count arg
  pushed androidboot.selinux=permissive past the cut, so the ROM booted
  enforcing and denied every unlabeled vendor binary. Proven with an
  A/B boot-image test on the phone; permissive is now the first
  argument and sim_count moved to init.nikel.rc (BUGFIXES 37). Also
  fixed: /dev/fm was chmod'ed 0666 by init but ueventd's vendor rule
  set it back to 0660 - that rule is patched at extract time now
  (BUGFIXES 38). The ROM kernel is the GT915L-enabled 20261228 Image
  (the one the maintainer's phone has been running). Needs a ROM
  rebuild to ship.

## Status (V35)
- Built-in Camera2 video mode now uses the flexible `[5000,30000]` FPS
  range on nikel instead of the fixed `[30000,30000]` range. Video mode
  goes through `VideoModule` on the Camera1 path and missed the legacy
  Camera2 shim FPS fix (V32); fixed 30 fps caps AE exposure and leaves
  low-light video dark. Bright scenes still run at 30 fps; low light can
  drop the frame rate to lengthen exposure (BUGFIXES 51).

## Status (V34)
- Built-in Camera2 rear video no longer defaults to a broken UHD 4K
  profile: the MTK v1 HAL advertises 4K in its CamcorderProfile, but 4K
  recording fails with zero video samples and `MediaRecorder error ...
  extra=-1007`, saving no file. The Camera2 app now treats
  `QUALITY_2160P` as unsupported on nikel, so the default `large`
  setting maps to HD 1080p and UHD 4K is removed from the video quality
  list (BUGFIXES 50). Rear 1080p recording saves normally with audio.

## Status (V33)
- Camera2 HDR is genuinely broken on this MTK v1 HAL: the HAL runs
  ZSD HDR fusion and encodes a JPEG, but reports completion with
  proprietary callback types (`notify 0x40000000`, `data 0x20000000`)
  instead of the standard `CAMERA_MSG_SHUTTER` / JPEG callback. The
  framework drops them, so Camera2 never receives the frame and times
  out after 4 s (BUGFIXES 49). A direct Camera1 test app confirmed
  `scene-mode=hdr` never delivers `onPictureTaken` even after the HAL
  finishes encoding. The built-in Camera2 app now forces HDR off and
  hides the HDR option; use OpenCamera's software HDR (exposure
  bracketing + merge) instead.

## Status (V32)
- Camera2 preview and rear photos were much darker than OpenCamera in
  low light (Camera2 EXIF 30 ms / ISO 394 vs OpenCamera 60 ms / ISO
  1034; preview luma ~3-4x lower). The framework legacy Camera2 shim
  defaulted request templates to the fixed `[30,30]` FPS range (highest
  upper bound, tie-break highest lower bound), which caps AE exposure
  on this MTK v1 HAL. Preview and still-capture templates now prefer
  the flexible `[5,30]` range (highest upper bound, tie-break lowest
  lower bound), like OpenCamera; recording keeps `[30,30]` for steady
  fps. An on-phone parameter-isolation test showed metering areas were
  irrelevant and `[5,30]` restored the brightness (BUGFIXES 48). Needs
  a ROM rebuild (frameworks/base) together with the Camera2 AF-trigger
  patch to ship.

## Status (V31)
- The hotspot 5 GHz band choice is now hidden when the current country
  does not allow the upper 5 GHz sub-band (or the country code is
  unknown), instead of showing 5 GHz while the framework falls back to
  2.4 GHz. Supported countries (e.g. Indonesia) still show the picker
  (BUGFIXES 47).

## Status (V30)
- Hotspot 5 GHz is now guarded by a framework regulatory check: the
  upper-band channel is validated against the current country's
  wireless-regdb rules; an unknown/disallowed country or no usable
  upper channel falls back to 2.4 GHz instead of transmitting in a
  forbidden band (BUGFIXES 46). The lower 5 GHz sub-band is never
  chosen (channel 36 is no-IR for AP mode on this driver).

## Status (V29)
- 5 GHz hotspot: the section-43 channel pick (first non-DFS entry =
  channel 36) made the hotspot invisible to all clients - the MTK
  driver flags 5180-5240 as no-IR for AP mode, hostapd refuses to
  start there ("Channel 36 (primary) not allowed for AP mode"), while
  5745-5805 are accepted and actually beacon (verified with a
  host-side scan: SSID at 5745 MHz, channel 149, signal 94). The pick
  now prefers the upper non-DFS sub-band, >= 5745 MHz
  (BUGFIXES 44).

## Status (V28)
- 5 GHz hotspot unlocked: Settings offered only "2.4 GHz Band" (and
  silently rewrote a stored 5 GHz band back to 2.4 GHz) because the
  AOSP default `config_wifi_dual_band_support` - the resource behind
  `WifiManager.isDualBandSupported()` and the band picker - was never
  set in the device overlay. The overlay now sets it. Nothing else
  was broken: with a persisted 5 GHz band the ROM already brought the
  AP up on channel 149-161 (AP-ENABLED, hostapd_cli state=ENABLED,
  ap0 up with 192.168.43.1/24, tethering running) (BUGFIXES 42).
- The 5 GHz hotspot channel is now picked deterministically - the
  first non-DFS entry of the HAL's AP-valid list (fixed channel 36 as
  fallback when the HAL gives no list) - instead of a random entry
  that changed on every restart and could land on a DFS channel, the
  residual imperfection of the LOS 14.1 fix (BUGFIXES 43).

## Status (V27)
- ROM build unblocked: the unused recovery.img (the ROM zip only flashes
  system, boot and the logo; TWRP stays on the partition) kept failing
  its size check once the required Goodix GT915L driver (+102 KB,
  kernel patch 0025) pushed it 92 KB over the real 16 MiB partition's
  build budget. Its declared partition size is now a 32 MiB build
  budget for the artifact - `TARGET_NO_RECOVERY` was tried first, but
  in this build system it also disables the OTA zip entirely
  (bacon broke), and ramdisk stripping left only ~1 KB of margin
  (BUGFIXES 40).
- Camera2 (the ROM's camera app) rear photos no longer wait 10 s:
  the active `CaptureModule`/OneCamera legacy JPEG capture submitted
  only a JPEG request, so the MT6631 HAL v1 precapture gate waited for
  an AF-done event that never came (10 s timeout per shot). The
  legacy capture command now submits an explicit
  `CONTROL_AF_TRIGGER_START` request right before `takePicture`, so
  the capture runs while the AF sweep is in flight (the same sequence
  as the fast third-party camera app; BUGFIXES 41 and 45).

## Status (V26)
- FM radio scan and seek now find only stations that really produce
  sound: the app verifies each chip candidate/seek result by measuring
  ~200 ms of demodulated audio RMS, dropping the silent 1.7 MHz spur
  comb and hopping past it on next/prev. The tuned `fm_cust.cfg`
  thresholds (RSSI -269, SMG 3000, ATDC 6500), applied at extract time,
  cut the sideband-leak crowd, and kernel patch 0026 removes the
  hardcoded `ATDEV >= ATDC` sync gate so 106.2 MHz survives bad-metric
  days. Scan lists 6-8 active stations; 106.2 is found on every scan.
  Manual tuning has a SeekBar slider; the bottom strip (with slider)
  stays visible even with zero favorites, and the play/stop button sits
  at its right without covering it. All of this is built into the ROM:
  `PRODUCT_PACKAGES += FMRadio` installs the patched platform-signed
  privileged app as `/system/priv-app/FMRadio/FMRadio.apk` (patches
  0002/0003, extract-files.sh cfg fixup, kernel 0026). See BUGFIXES
  section 39. Needs a ROM rebuild to ship.

## Credits
- SHIFTPHONES: kernel and vendor base (SHIFT5me)
- LineageOS project
- Mainline Linux yamaha-yas530 driver (YAS537 support)
- IR Blaster fix from Ruben's nikel defconfig

## Note
Proprietary vendor files are not included in this repository.

## Dev. Notes:
The lowest end of devices has been used in development, meaning the 2+16GB and 3+32GB variants, this proves how capable these devices were,
and the poor decison from Mediatek's part on not supporting this chip longer or at all, as history shows it.
Planned for later: Aquire 4+64GB high end model for testing.

## Warning
Flash at your own risk. Only boot, system (and logo) are written by this ROM.
Never flash preloader, lk, modem, tee or nvram partitions from other devices.
Back up nvram/nvdata before trying anything.
Panel/touch variants: the kernel source now includes all three LCM drivers
(BOE nt35532 and Tianma nt35596/phantom_2, selected by LK at boot) and the
FT5346 suspend/resume fix, but the 20261206 release ZIP still contains the
previous BOE-only kernel — Tianma units will bootloop and FT5346 units keep
the old touch behaviour on that release until the next ROM build.
Touchscreen: FocalTech FT5346 units are verified; the Goodix GT915L
second-source driver is now compiled in (no regression on FT5346 units, but
no GT915L unit has tested it yet); Atmel maXTouch MXT308U touch panels (also
shipped in stock nikel units) have no driver yet — Xiaomi never released
that source. See BUGFIXES §28, §29, §30 and §32.

## TEE / gatekeeper notes (Kinibi, trustonic t-base 302C)
- The `mobicore` service is defined ONLY in `/system/etc/init/nikel-fp.rc`
  (patched mcDriverDaemon, TA storage in /data/misc/mcregistr — PM keeps
  deleting /data/app/mcRegistry at every boot, see the 14.1 BUGFIXES 10b-f).
  A duplicate `service mobicore` in the ramdisk init.nikel.rc silently shadows
  it (ramdisk parses first) and brings the bug back: enroll succeeds, verify
  always fails ("wrong pattern" even with the correct pattern).
- `/system/bin/ld.mc` MUST be MIUI nikel's binary (md5 da91bbd0…), shipped
  from goodix/ via PRODUCT_COPY_FILES. Android 8.1's core_minimal.mk installs
  AOSP's own mclinker as `ld.mc` (md5 ed347ec0…), which silently replaces
  nikel's: the TEE then links trustlets with the wrong linker — gatekeeper
  enroll writes key files but verifyChallenge never matches, and the TA's
  secure storage (rootcont) is never created. Android 7.1 did not install
  ld.mc, which is why the 14.1 build worked without a patch.
  patches/build/make/0001-kinibi-remove-aosp-ld-mc-nikel-ships-its-own.patch
  removes the AOSP module from PRODUCT_PACKAGES so the blob wins.
