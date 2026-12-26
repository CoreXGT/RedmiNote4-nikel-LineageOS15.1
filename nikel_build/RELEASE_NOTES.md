# LineageOS 15.1 for Redmi Note 4 MTK (nikel) — next build

> Draft release notes. Fill in the ZIP filename, date and SHA256 after
> building, then paste into the GitHub Release description.

**File:** `lineage-15.1-<YYYYMMDD>-UNOFFICIAL-nikel.zip`
**SHA256:** `<fill after build: sha256sum lineage-15.1-*-nikel.zip>`
**Verify:** print the hash and compare — do not use `sha256sum -c <zip>`
(that flag expects a checksum *file*, not the ZIP itself). See
`BUG_REPORTING.md` §0.

## Fixed since 20261206

- **Zram swap now actually enabled at boot.** The fstab entry added earlier
  (1 GB zram) only took effect on manual commands: Android 8.1's `mount_all`
  skips swap entries and no rc file invoked `swapon_all`, so `/proc/swaps`
  stayed empty. `init.mt6797.rc` now runs `swapon_all /fstab.mt6797` right
  after `mount_all`; `/proc/swaps` shows ~1 GB swap on boot.
- **Bootloop on Tianma-panel units (issue #3).** The 20261206 kernel only
  contained the BOE LCM driver, so units whose LK reports
  `nt35596_fhd_tianma_phantom` panicked in `disp_lcm_probe`. The kernel now
  builds both LCM drivers and also registers the
  `nt35596_fhd_tianma_phantom_2` board-revision name found in stock MIUI;
  the driver matching the LK panel name is selected at boot. The
  Tianma-only and triple-LCM test kernels booted the reporter's Tianma unit;
  the triple kernel is also verified on BOE hardware locally.

Highest thanks to @kar-jel for the bootloop logs and on-device testing.

- **Left capacitive key opened Menu instead of Recents (issue #3).** The
  touchscreen input device is `mtk-tpd`, but only `mtk-tpd-kpd.kl` was
  shipped, so 139 fell back to `Generic.kl` = MENU. The ROM now ships
  `keylayout/mtk-tpd.kl` (139 = APP_SWITCH, 172 = HOME, 158 = BACK) next to
  `mtk-tpd-kpd.kl`. Workaround on an installed build (root): copy
  `/system/usr/keylayout/mtk-tpd-kpd.kl` to `mtk-tpd.kl`, chmod 644, reboot.
  See BUGFIXES §29.

- **FT5346 touch lost reports after screen lock/unlock (issue #3).**
  Dragging icons became laggy/sticky, fast typing produced the secondary
  symbol of a key, and touch felt dead until reboot. The vendor resume path
  power-cycled the controller and wrote a partial register set instead of
  replaying probe init, so after the first screen cycle the panel stopped
  reporting. Suspend now keeps the controller powered and resume just
  re-enables the IRQ and cover mode; the falling-edge EINT is unchanged
  (level-low storms on BOEN units). Verified on the BOEN FT5346 unit
  (fw T0.0): pattern unlock, tap, swipe/drag, 4-finger multi-touch and
  repeated screen-off/on cycles. The per-event `[B]` printk spam is now
  `pr_debug`, and the dead charging block (`0x8B`) is removed.
  See BUGFIXES §30. Still to confirm by testers: FT5346 fw `T0.a` and
  Tianma-panel FT5346 units.

- **Kernel cmdline now forwards `androidboot.opt_sim_count=2`**, so the
  vendor RIL's `getMdMaxSimCount()` sees the real slot count instead of
  relying on a default. Hygiene from the issue #4 investigation (credit:
  kar-jel proved the cmdline forwards it); not the root cause of the
  pre-4G SIM subscription failure — that lives in the vendor RIL's
  classic-SIM identification path and is still under investigation.

- **3.5 mm headset not detected (issue #5).** Two defects stacked: the
  kernel built ACCDET for the PMIC EINT path while nikel's jack is wired
  to AP GPIO92/EINT92 (stock MIUI uses the AP path), and the framework
  ignored ACCDET's input switch events because
  `config_useDevInputEventForAudioJack` was not set. The kernel now uses
  `CONFIG_ACCDET_EINT` and the device overlay enables the flag: plug and
  unplug are detected, audio routes to the headset and back, and the
  headset mic / media keys report through the ACCDET input device.
  See BUGFIXES §31.

## Known issues

- **Touchscreen:** FocalTech FT5346 is the only panel guaranteed to work
  (the suspend/resume report loss is fixed in this build). Goodix GT915L
  and Atmel MXT308U touch panels (also shipped in stock nikel units) are
  not compiled in yet — touch will not work on those units.
  See `BUG_REPORTING.md` for the commands we need (`/proc/tp_info`, the
  `disp_lcm_probe` line, `dmesg`).
- **Pre-4G (2G-only) SIM:** on at least one 3/64 unit a pre-4G Telkomsel SIM
  attaches to GSM/EDGE at modem level but is never registered as a
  subscription ("No SIM card — Emergency calls only", issue #4, under
  investigation). 4G/USIM cards are unaffected as far as tested.
- **SIM 2 / airplane mode:** after an airplane-mode cycle SIM 2 can stay
  out of service while SIM 1 recovers; toggling SIM 2 or rebooting helps.
- **Calls:** voice calls do not work (never worked since the 7.1 base).
  Mobile data works on 2G and LTE; 3G is untested.
- **Tap to wake:** not supported.
- **Off-charging:** no charging animation — with the charger connected while
  powered off, the phone boots straight to Android (charging itself works).
- **Fingerprint:** Goodix works (enroll + unlock, survives reboots);
  FPC1145 is partial.

## Install

- TWRP → Wipe → **Format Data** (type `yes`) — a plain wipe is not enough
  coming from another ROM (encrypted `/data` footer).
- Flash the ZIP from TWRP. For Google services use **MindTheGapps 8.1
  arm64**; OpenGApps 8.1 pico (20220215) bootloops on this ROM (issue #3).
  Or use F-Droid/Aurora Store for apps.
- This ROM only writes boot, system (and logo). **Never** flash preloader,
  lk, modem, tee or nvram partitions from another device. Back up
  nvram/nvdata first.
- SELinux stays **Permissive** on this build by design (see BUGFIXES.md).

## Reporting bugs

Please read `BUG_REPORTING.md` first and use the Bug report form. Reports
without logs cannot be diagnosed. Never upload nvram/nvdata/proinfo/
devinfo/tee/preloader/lk dumps, and remove IMEI/serial/phone/MAC/Wi-Fi
identifiers from logs.

Full status table and detailed fix history: `README.md`, `BUGFIXES.md`.
