# Source patches for Lineage 15.1

Each file `patches/<path>/<name>.patch` is applied with `git apply` inside
`<path>` of the Lineage source tree (for example `frameworks/opt/telephony`).
`nikel_lineage_build.sh extract` applies them and skips ones already applied.

- `frameworks/opt/telephony/0001-...`: lets a device turn off AOSP radio
  capability switching (`ro.telephony.disable_rc_switch=true`). The switch is
  only needed when `isLteSupport()` is 0: with `ro.boot.opt_lte_support`
  unset, SHIFT's MediaTek RIL fails the capability requests and the retries
  keep the radio off. On nikel we now pass `androidboot.opt_lte_support=1`
  (BoardConfig.mk) so `isLteSupport()` is 1, the capability requests succeed,
  and the switch is left enabled (`ro.telephony.disable_rc_switch=false` in
  system.prop) so the framework negotiates the LTE-capable RAT.
- `packages/apps/FMRadio/0001-nikel-fm-radio.patch`: makes the AOSP sprout
  FM app work on nikel's MT6631 stack: scales powerUp/tune arguments to
  the app's 100 kHz station units, declares the 8 extra natives MTK
  libfmjni registers (RegisterNatives is all-or-nothing), and replaces
  hidden APIs that do not compile against O (com.android.internal.R,
  StorageManager volume calls, RADIO_TUNER). See BUGFIXES section 36.
- `packages/apps/FMRadio/0002-audio-verified-scan.patch`: verifies every
  scan candidate and seek/next/prev result by measuring the demodulated
  FM audio RMS (AudioRecord source 1998 / FM_TUNER render path), dropping
  silent spur-comb entries and hopping past them on seek. See BUGFIXES
  section 39.
- `packages/apps/FMRadio/0003-manual-tuning-slider.patch`: adds the
  manual frequency SeekBar (programmatic, so no new resource IDs are
  needed), keeps the bottom slider strip visible with zero favorites,
  and centers the play/stop button on the slider row so it does not
  cover the slider. See BUGFIXES section 39.
- `packages/apps/Camera2/0001-nikel-af-trigger-before-legacy-jpeg-capture.patch`:
  fixes the 10 s precapture timeout in the ROM's Camera2 app. The
  active photo path is `CaptureModule` -> `OneCamera` v2
  (`LEGACY_JPEG`) -> `SimpleImageCaptureCommand`, which submits one
  JPEG capture request with no AF trigger. The MT6631-era MTK HAL v1
  precapture gate (`needAF:0 ... withAF:1`) waits for an AF-done event
  during `takePicture`; with no sweep in flight it deadlocks for 10 s.
  The patch submits an explicit `CONTROL_AF_TRIGGER_START` request
  (mapped to Camera1 `autoFocus()` by the framework legacy Camera2
  shim) immediately before the JPEG request, so `takePicture` runs
  while the AF sweep is in flight - the same sequence as the fast
  third-party cameras on this device. See BUGFIXES sections 41 and 45.
- `packages/apps/Camera2/0002-nikel-disable-broken-hdr-scene-mode.patch`:
  disables and hides the HDR scene-mode option on nikel. The MTK v1
  HAL executes ZSD HDR and encodes a JPEG, but reports completion with
  proprietary callback message types (`notify 0x40000000`, `data
  0x20000000`) instead of `CAMERA_MSG_SHUTTER`/`CAMERA_MSG_COMPRESSED_IMAGE`,
  so the standard Camera1 client and the legacy Camera2 shim never get
  the JPEG and time out. HDR is forced off (any stale saved HDR support
  mode is overwritten with `none`) and the UI toggle/indicator is
  hidden. Use OpenCamera's software HDR as the workaround. See BUGFIXES
  section 49.
- `frameworks/opt/net/wifi/0001-nikel-5ghz-softap-deterministic-non-dfs-channel.patch`:
  makes the 5 GHz hotspot channel deterministic. AOSP picks a random
  entry from the HAL's AP-valid frequency list on every hotspot start
  (observed hopping between 5745/5785/5805 MHz), which can also land on
  a DFS channel - the residual problem of the LOS 14.1 fix (its
  section 11: "only non-DFS channels are guaranteed"). The patch picks
  the first non-DFS frequency, and when the HAL gives no channel list
  it keeps the user's 5 GHz band with the fixed channel 36 instead of
  silently falling back to 2.4 GHz. See BUGFIXES sections 42-43.
- `frameworks/opt/net/wifi/0002-nikel-prefer-upper-non-dfs-5ghz-subband.patch`:
  the section-43 pick chose channel 36 (the first non-DFS entry of the
  HAL list), but the MTK driver flags 5180-5240 as no-IR for AP mode,
  so hostapd refuses to start there ("Channel 36 (primary) not allowed
  for AP mode" -> AP-DISABLED) and the hotspot is invisible to every
  client. The pick now prefers the first non-DFS entry >= 5745 MHz
  (accepted and verified beaconing - a host-side scan sees the SSID at
  5745 MHz, channel 149), falling back to the first non-DFS entry for
  other domains. See BUGFIXES section 44.
- `frameworks/opt/net/wifi/0003-nikel-country-aware-upper-5ghz-fallback.patch`:
  framework regulatory guard for the upper 5 GHz band. Because this
  ROM never sends the country code to the driver, the HAL's AP-valid
  frequency list is not filtered by the user's country. The patch
  carries a table generated from wireless-regdb 2026.05.30 and only
  picks (or accepts) upper-band channels 149-165 that fit inside a
  non-NO-IR, non-DFS regulatory range for the current country. Missing
  or unknown country, or no usable upper channel, falls back to 2.4 GHz
  instead of emitting on a forbidden band; it never falls back to the
  no-IR lower 5 GHz sub-band. `SoftApManager` uses the resolved
  `localConfig.apBand` for its country-code failure gate. See BUGFIXES
  section 46.
- `frameworks/base/0001-nikel-add-5ghz-ap-band-support-query.patch`:
  adds the hidden `WifiManager.is5GHzApBandSupported()` and its
  `IWifiManager` AIDL method so Settings can query whether the soft AP
  may offer the upper 5 GHz band in the current regulatory domain. See
  BUGFIXES section 47.
- `frameworks/opt/net/wifi/0004-nikel-expose-upper-5ghz-support-query.patch`:
  exposes `ApConfigUtil.isUpper5GBandAllowed()` from the country table
  and implements `WifiServiceImpl.is5GHzApBandSupported()` by combining
  the dual-band resource with the country check. See BUGFIXES section 47.
- `packages/apps/Settings/0001-nikel-hide-unsupported-5ghz-hotspot-band.patch`:
  hides the band row in `WifiApDialog` and the band preference in
  `WifiTetherApBandPreferenceController` when 5 GHz is unsupported, and
  keeps the saved band on 2.4 GHz. See BUGFIXES section 47.
- `frameworks/base/0002-nikel-prefer-flexible-fps-range-for-legacy-camera2.patch`:
  makes the legacy Camera2 shim's default request templates for
  preview and still capture pick the flexible FPS range with the
  highest upper bound and lowest lower bound (`[5000,30000]` on nikel)
  instead of the fixed `[30000,30000]`. The MTK v1 HAL caps AE exposure
  at fixed 30 fps, leaving Camera2 preview and photos ~2.3 EV darker
  than OpenCamera. Recording keeps the old tie-break for steady frame
  rate. See BUGFIXES section 48.
- `packages/apps/Camera2/0003-nikel-cap-video-quality-at-1080p.patch`:
  makes `SettingsUtil.isVideoQualitySupported()` reject
  `CamcorderProfile.QUALITY_2160P` on nikel even though the MTK v1 HAL
  advertises 4K. Recording 4K fails with zero video samples and
  `MediaRecorder error ... extra=-1007`; skipping 4K makes the default
  `large` quality resolve to 1080p and removes UHD 4K from the video
  quality list. See BUGFIXES section 50.
- `packages/apps/Camera2/0004-nikel-use-flexible-fps-range-for-video.patch`:
  changes `VideoModule.setCameraParameters()` on nikel to request the
  flexible FPS range (`[5000,30000]`) instead of the fixed
  `[30000,30000]` range. Video mode uses the Camera1 portability path
  directly, so it missed the legacy Camera2 shim FPS fix (section 48);
  fixed 30 fps caps AE exposure and leaves low-light video dark. See
  BUGFIXES section 51.
