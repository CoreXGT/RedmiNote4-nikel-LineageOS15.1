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
