# LineageOS 15.1 for Redmi Note 4 MTK (nikel)

Unofficial port of LineageOS 15.1 (Android 8.1) to the Xiaomi Redmi Note 4
MediaTek version (codename nikel, MT6797 Helio X20).
This project aims at resurrecting a long forgotten phone with a very capable SOC.

## Goal
A daily-usable Android 8.1 for nikel, built on SHIFTPHONES' open
MT6797 Oreo kernel, with nikel's own drivers ported on top.

## Notes
if you want Google play services (Playstore, etc..) install <a href="https://opengapps.org/?arch=arm64&api=8.1">Open GApps</a> or <a href="https://mindthegapps.com/">MindTheGapps 8.1 arm64 </a> (Recomended), if not here's some alternative:<br>
Note: OpenGApps arm64 8.1 pico (20220215) has been reported to bootloop on this ROM, see [issue #3](https://github.com/CoreXGT/RedmiNote4-nikel-LineageOS15.1/issues/3).<br>
<a href="https://f-droid.org/">F-Droid</a> is the app distribution ecosystem for Android where your user freedom comes first.<br>
<a href="https://auroraoss.com/files">Aurora Store</a> The most popular Google Play alternative, free and Open Source interface, simple and secure.

# Status

✅ = work <br>
⚠️ = problematic<br>
❌ = not work<br>
❓ = unknown

<table>
<tr>
</tr>
<tr>
<td>

| Names | status | note |
|---|---|---|
| Display | ⚠️ | ✅ **nt35532_fhd_boe_vdo_lcm** (BOE, verified locally) <br> ✅ **nt35596_fhd_tianma_phantom** (verified by the reporter of issue #3 on a Tianma unit; one triple-LCM kernel boots both) <br> ❓ **nt35596_fhd_tianma_phantom_2** (alias compiled in, no hardware test yet) |
| Touch | ⚠️ | ✅ **FocalTech FT5346 (FT53D46)**, suspend/resume fixed (BUGFIXES §30) <br> ⚠️ **Goodix GT915L** (GT9XX driver compiled in, no hardware test yet. [BUGFIXES §32](device_xiaomi_nikel/BUGFIXES.md)) <br> ❌ **Atmel maXTouch MXT308U** (not compiled in yet) |
| Sound | ✅ |  |
| 3.5 mm headset | ✅ | detected, audio routes to headset and back (kernel ACCDET AP-EINT + framework flag; [BUGFIXES §31](device_xiaomi_nikel/BUGFIXES.md)) |
| Wi-Fi | ✅ |  |
| Bluetooth | ✅ |  |
| GPS | ✅ |  |
| Sensors | ✅ |  |
| 2G/LTE data | ✅ | ❓ 3G untested |
| 2G/3G-only SIM Card (pre-4G) | ❌ | Emergency only, see [issue #4](https://github.com/CoreXGT/RedmiNote4-nikel-LineageOS15.1/issues/4) |
| IMEI | ✅ |  |
| Compass (YAS537) | ✅ |  |
| IR blaster | ✅ | verified end-to-end against a Daikin AC (HAL built from source; [BUGFIXES §33](device_xiaomi_nikel/BUGFIXES.md)) |
| capacitive-key light | ✅ |  |
| Fingerprint | ⚠️ | ⚠️ **FPC1145** (partial) <br> ✅ **Goodix** (works) |
| Camera (Front/Back) | ✅ |  |
| flash/flashlight | ✅ |  |
| dual-SIM | ✅ | SIM 2 used to lose signal after every airplane-mode cycle until reboot; fixed with an init-triggered RIL restart on APM exit ([BUGFIXES §34](device_xiaomi_nikel/BUGFIXES.md)) |
| Call | ❌ | never work since 7.1 |
| USSD | ✅ |  |
| Hotspot | ✅ | 2.4 + 5 GHz: the band picker was gated off by the unset AOSP dual-band flag, not by the Wi-Fi stack (a persisted 5 GHz band came up on channel 149-161 before any change) ([BUGFIXES §42](device_xiaomi_nikel/BUGFIXES.md)); 5 GHz picks a deterministic non-DFS channel from the upper sub-band (>= 5745 MHz) - channel 36 is no-IR for AP mode on this driver ([BUGFIXES §43](device_xiaomi_nikel/BUGFIXES.md), [§44](device_xiaomi_nikel/BUGFIXES.md)); a framework regulatory guard falls back to 2.4 GHz when the current country does not allow the upper band or is unknown, and Settings hides the 5 GHz band choice in that case ([§46](device_xiaomi_nikel/BUGFIXES.md), [§47](device_xiaomi_nikel/BUGFIXES.md)) |
| Miracast/Cast | ✅ | verified end-to-end against the Windows 11 "Wireless Display" sink: discovery, P2P, WFD session, H.264 720p30 + AAC, audio & video confirmed ([BUGFIXES §35](device_xiaomi_nikel/BUGFIXES.md)); real-TV test pending |
| FM/AM Radio | ✅ | FM works end-to-end: in-tree FMRadio app + libfmjni built from source with app-side patches ([BUGFIXES §36](device_xiaomi_nikel/BUGFIXES.md)); verified power up, scan, seek, earphone + speaker output, favorites. AM not applicable (MT6631 is FM-only); RDS display/recording untested |
| SDCARD | ✅ | FAT, FAT32, EXFAT, NTFS |


</td>
<td>

| Names | status | note |
|---|---|---|
| Video playback / MDP | ✅ |  |
| Fingerprint enroll + unlock (Goodix) | ✅ | works |
| fingerprint survives reboots | ✅ |  |
| Tap to wake | ❌ |  |
| Bckup menu in setting | ⚠️ | it show nothing if you not install Google Play Services |
| Front camera resolution | ⚠️ | it wrong but camera work |
| Off-charging | ⚠️ | No charging animation: with the charger connected while powered off, the phone boots straight to Android (off-mode-charge=0); the PMIC still charges. See [BUGFIXES §24](device_xiaomi_nikel/BUGFIXES.md). |

</td>
</tr>
</table>


## Reporting bugs

This is an unofficial port; a report without logs cannot be diagnosed.
Please read **[BUG_REPORTING.md](BUG_REPORTING.md)** first, then open a
[bug report](https://github.com/CoreXGT/RedmiNote4-nikel-LineageOS15.1/issues/new?template=bug_report.yml).

Include the exact build (ZIP filename + SHA256/MD5), the device variant
(RAM/storage), the previous ROM, the TWRP version, whether you used
**Format Data** (not just Wipe), and the logs listed in the guide
(`pstore`, `last_kmsg`, `dmesg`, `logcat`, TWRP log).

Never upload `nvram`, `nvdata`, `proinfo`, `devinfo`, `tee1/tee2`,
`preloader` or `lk` dumps, and remove IMEI/serial/phone number/MAC/Wi-Fi
name from the logs.

## Credits
- SHIFTPHONES: kernel and vendor base (SHIFT5me)
- LineageOS project
- Mainline Linux yamaha-yas530 driver (YAS537 support)
- IR Blaster fix from Ruben's nikel defconfig
- Burnutec for the idea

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
(BOE nt35532 and Tianma nt35596/phantom_2, selected by LK at boot) plus the
FT5346 suspend/resume fix, but the 20261206 release ZIP still contains the
previous BOE-only kernel — Tianma units will bootloop and FT5346 units keep
the old touch behaviour on that release until the next ROM build.
Touchscreen: FocalTech FT5346 units are verified; the Goodix GT915L
second-source driver is now compiled in (no regression on FT5346 units, but
no GT915L unit has tested it yet); Atmel maXTouch MXT308U touch panels (also
shipped in stock nikel units) have no driver yet — Xiaomi never released
that source. See [BUGFIXES §28](device_xiaomi_nikel/BUGFIXES.md), §29,
§30 and §32.
