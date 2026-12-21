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

## Known issues

- **Touchscreen:** only FocalTech FT5346 units are guaranteed to work.
  Goodix GT915L and Atmel MXT308U touch panels (also shipped in stock nikel
  units) are not compiled in yet — touch will not work on those units.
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
- Flash the ZIP from TWRP. Optionally install Open GApps (arm64, 8.1) or
  F-Droid/Aurora Store for apps.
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
