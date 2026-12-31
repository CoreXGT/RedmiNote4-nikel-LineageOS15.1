# BUGFIXES — nikel (Redmi Note 4 MTK) on LineageOS 15.1

English on purpose (public repo).

## 11. Pattern/PIN "wrong" + fingerprint dead after tee1 was replaced (2026-11)

### Symptoms
- Enroll succeeds, but `locksettings verify --old <pattern>` always fails
  silently; unlocking with the correct pattern says "wrong pattern".
- TEE gatekeeper TA (`tlTeeGatekeeper` UUID 05060000, V005) loads and closes
  cleanly on every call, but writes no throttle/failure records and never
  creates the SFS root container (`/data/misc/mcregistr/00000000.rootcont`).
- mcDriverDaemon at startup:
  `Product ID is t-base-Mediatek-Armv8-Android-302C-V009-20160503_140233_47`
  followed by two `(null)` lines (daemon's compatibility table does not know
  V009), then
  `ERROR: Cannot open /data/misc/mcregistr/07050500000000000000000000000000.tlbin`
  (the SFS trustlet is generated at runtime by the RTM; it never is here).

### Update 2026-11-27 — major correction after MIUI reflash test
Flashing MIUI (nikel_global 9.3.21) on the SAME device (same tee1/tee2, still
SHIFT V009) restored BOTH pattern unlock AND fingerprint. Conclusion: the TEE
OS in tee1 is NOT the root cause — V009 pairs fine with the nikel userspace
stack (daemon V006 + TA V005 + gatekeeper HAL). The remaining difference
between working MIUI and broken LOS 15.1 is the KERNEL side: MIUI runs the
nikel kernel (gud 302c driver V006 + nikel dtb), while the 15.1 build runs
the SHIFT kernel (gud V010 + SHIFT dtb). Next experiment: build the 15.1
boot.img with the nikel kernel (V006 driver + nikel dtb from
/mnt/System/ROM-nikel/android_kernel_xiaomi_nikel) and keep the 15.1 system.

(Side note from the same test: after LOS, /nvdata carries LOS SELinux labels
(system_file); MIUI enforcing then fails to mount the modem FS (ccci_fsd
stopped, IMEI unknown, SIM NOT_READY). Fix: `chcon -R u:object_r:nvdata_file:s0
/nvdata` from a root recovery. Harmless for LOS, which is permissive.)

### Root cause (original hypothesis — partially wrong, kept for the record)
The device's `tee1`/`tee2` partitions contain **SHIFT5me's TEE OS
(t-base 302C-V009)**, not nikel's. ROM flashing (MIUI, Lineage, LOS 14.1)
never writes the TEE partitions, so the mismatch survives every reflash:

    14.1 (works):   tee1 nikel (V005/V006 era) <-> gud 302c driver V006 <-> userspace V006
    15.1 (broken):  tee1 SHIFT V009              <-> gud 302c driver V010 <-> userspace V006

Experiments on the affected device:
- `gud` V006 driver + TEE OS V009  -> driver fails to initialize, TEE dead,
  bootloop (init watchdog reboot after ~170 s; no "MobiCore t-base-..." boot
  banner). Restored by reflashing the stock 15.1 boot image.
- `gud` V010 driver + TEE OS V009  -> TEE alive, enroll works, verify fails
  (this BUGFIXES entry).

The nikel TEE OS image is not shipped by Xiaomi in any fastboot ROM or OTA
(checked nikel_global 9.3.21 / V10.2.1.0 images and the MIUI recovery zips:
no tee1/tee2). A stock dump from any nikel device is required; TEE
partitions are never written by ROM flashing, so a dump from any nikel
(still MIUI, already LOS, whatever) contains the original TEE.

### Fix (pending part)
1. Obtain `tee1` + `tee2` stock nikel dumps (5 MiB each) from another nikel
   device (e.g. via TWRP `adb pull` of
   `/dev/block/platform/mtk-msdc.0/11230000.msdc0/by-name/tee1` and `tee2`).
   Verify they are nikel's (expect V006-era strings, NOT `302C-V009`).
2. Flash `tee1` + `tee2` (fastboot or dd from a custom recovery).
3. Flash the 15.1 boot image built with the nikel `gud/302c` V006 driver
   (prebuilt: `nikel-lineage-boot-V006.img` in nikel_build/) or build it:
   copy `drivers/misc/mediatek/gud/{Kconfig,Makefile,Makefile.include,302c}`
   from an nikel kernel tree (e.g.
   `/mnt/System/ROM-nikel/android_kernel_xiaomi_nikel`) over the SHIFT
   kernel tree and rebuild (`CONFIG_TRUSTONIC_TEE_VERSION="302c"` is already
   in nikel_defconfig; the V006 `ops.c` needs `set_cpus_allowed_ptr` +
   `&CPU_MASK_CPU0` on 3.18.60).
4. Wipe data, set a new pattern, verify.

### Related fixes already in this tree (15.1)
- `mcDriverDaemon`: the patched daemon (md5 6edae50d..., TA storage in
  `/data/misc/mcregistr`) ships from `goodix/`; the stock daemon entry was
  removed from `proprietary-files-nikel.txt` (PM deletes /data/app/mcRegistry
  at every boot).
- `service mobicore` is defined only in
  `goodix/system/etc/init/nikel-fp.rc`; the ramdisk duplicate in
  `rootdir/init.nikel.rc` was removed (it shadowed the patched daemon).
- `ld.mc` (Kinibi on-device trustlet linker) must be nikel's blob
  (md5 da91bbd0...), shipped via PRODUCT_COPY_FILES from `goodix/`;
  `patches/build/make/0001-kinibi-remove-aosp-ld-mc-nikel-ships-its-own.patch`
  removes Android 8.1's own mclinker `ld.mc` from PRODUCT_PACKAGES.
  (Without this the TEE links trustlets with the wrong linker; the symptom
  is the same "enroll ok, verify fails".)

## 12. Pattern/PIN fixed via software gatekeeper; fingerprint still blocked by kernel (2026-11-29)

### Ground truth from MIUI (the working reference)
MIUI 9.3.21 was flashed (boot+system, `fastboot flash` from the global images
folder) and re-tested with a data wipe: pattern, fingerprint and (after the
nvdata label fix) IMEI all worked. Key observation: on MIUI, `/data/app/
mcRegistry/` contains ONLY `TbStorage/05060000.../` — no `00000000.rootcont`
and no generated `07050500...tlbin`. This DISPROVES the SFS/rootcont storage
theory from §11: the Kinibi gatekeeper TA works fine without any rootcont
file. The userspace TEE stack on MIUI is byte-identical to ours (same md5s:
mcDriverDaemon 6edae50d, ld.mc da91bbd0, gatekeeper HALs, TAs), so the
difference is NOT userspace either.

### The actual fix for pattern/PIN: software gatekeeper fallback
On LOS 15.1 the HIDL gatekeeper HAL (`android.hardware.gatekeeper@1.0-service`
+ `gatekeeper.mt6797.so`) loads the Kinibi TA `tlTeeGatekeeper` fine, but
`gatekeeperd` verify always fails silently (TA session opens and closes in
3-5 ms, no error). Android 8.1's `gatekeeperd` has a built-in software
fallback (`system/core/gatekeeperd/gatekeeperd.cpp`: "falling back to software
GateKeeper" when `IGatekeeper::getService()` fails).

This is now the DEFAULT in the tree: `device.mk` no longer builds/installs
`android.hardware.gatekeeper@1.0-service` (PRODUCT_PACKAGES entry removed),
so the service never starts and gatekeeperd falls back automatically. On an
already-flashed device the same effect is achieved by renaming (reversible):

```
mv /system/vendor/etc/init/android.hardware.gatekeeper@1.0-service.rc{,.bak}
mv /system/vendor/bin/hw/android.hardware.gatekeeper@1.0-service{,.bak}
mv /system/vendor/lib64/hw/gatekeeper@1.0-impl.so{,.bak}
mv /system/vendor/lib/hw/gatekeeper@1.0-impl.so{,.bak}
```

After reboot, logcat shows `gatekeeperd: falling back to software GateKeeper`,
pattern/PIN enroll+verify work normally (scrypt-based, no TEE). This is the
standard AOSP configuration for devices without a working TEE gatekeeper.

### Dual SIM (fixed in tree)
`system.prop` now sets `persist.radio.multisim.config=dsds` (was `ss`). The
stock modem (MOLY.LR11.W1603_MD_MP_V13.18.P90, md1img partition) is dual-SIM
capable; with `ss` only slot 1 was served (SIM2 invisible, IMEI2 showed the
same value as IMEI1 via iphonesubinfo - a framework reporting quirk; Settings
shows the correct per-slot IMEIs from nvdata). With `dsds` both slots
register (`gsm.sim.state=READY,READY`, two operators in
`gsm.sim.operator.numeric`). On an already-flashed device:
`setprop persist.radio.multisim.config dsds` (persist prop, survives reboot).

### Fingerprint on 15.1: ROOT CAUSE FOUND via TEE tracing (2026-11-29)
Earlier notes blamed "gud/302d + Kinibi V009 kernel mismatch". That was WRONG
twice over:

1. The SHIFT V010 kernel image (strings on the decompressed Image) contains
   `../drivers/misc/mediatek/gud/302c/gud/MobiCoreDriver/mem.c` - V010 uses
   gud **302c**, the same driver as nikel/MIUI (diff nikel vs SHIFT 302c is
   only set_cpus_allowed_ptr for 3.18.60 + extra TlcTui files). No driver
   mismatch exists.
2. strace of the enroll path shows goodixfingerprintd (pid) registers the
   TCI buffers directly on /dev/mobicore-user (MC_IO_REG_WSM nr 6, then
   MC_IO_UNREG_WSM nr 7) while mcDriverDaemon performs the actual TA invoke
   loop on /dev/mobicore (MC_IO_RESOLVE_WSM nr 0xf, LOCK/UNLOCK nr 8/9,
   YIELD nr 3 x ~2300, NSIQ nr 4 x ~870). **Every ioctl returns 0** - the
   kernel/driver layer is healthy. The TEE MobiCore logger (dmesg, tag
   `[378:mc_log]`) then shows the real failure from inside the TA:

     [GF_TA][DEBUG][gf_ta] [gf_ta_enroll] enter, group_id:0
     [GF_TA][ERR][gf_ta] [gf_ta_enroll] token authenticate failed
     [GF_TA][DEBUG][gf_ta] [gf_ta_enroll] exit, err:1058

So enroll was rejected by the Goodix TA because the **gatekeeper auth token
could not be authenticated**. With the software gatekeeper active, tokens are
generated by SoftGateKeeperDevice in userspace (scrypt) and the TA (which
validates them against the TEE-held key, same mechanism on MIUI) can never
accept them. The 00000422/1058 and 000003eb codes seen in TeeGpClient are the
TA's own response codes relayed back, not kernel errors.

### Why the HW gatekeeper never worked on this build (the real bug)
With HW gatekeeper "active" (pre-2026-11-29) gatekeeperd verify failed
silently. Re-enabling the HAL on 2026-11-29 exposed the true cause in logcat:

    E android.hardware.gatekeeper@1.0-service: Could not get passthrough
      implementation for android.hardware.gatekeeper@1.0::IGatekeeper/default.
    W hwservicemanager: getTransport: Cannot find entry
      android.hardware.gatekeeper@1.0::IGatekeeper/default in either
      framework or device manifest.
    W gatekeeperd: falling back to software GateKeeper

The SHIFT tree shipped only the passthrough *service* binary, never the
`android.hardware.gatekeeper@1.0-impl.so` (the AOSP shim in
hardware/interfaces/gatekeeper/1.0/default/Gatekeeper.cpp that wraps the
legacy libhardware module via hw_get_module("gatekeeper") ->
gatekeeper.mt6797.so -> Kinibi tlTeeGatekeeper TA), AND the device manifest
entry for android.hardware.gatekeeper was removed ("software gatekeeper
until Trustonic"). The HW gatekeeper therefore never registered - not once,
on any boot of this ROM.

### Fix in the tree (gatekeeper HW restored)
- `device.mk`: PRODUCT_PACKAGES re-adds `android.hardware.gatekeeper@1.0-service`
  and adds `android.hardware.gatekeeper@1.0-impl` (AOSP shim; builds from
  hardware/interfaces/gatekeeper/1.0/default).
- `manifest.xml`: android.hardware.gatekeeper entry restored
  (transport passthrough arch 32+64).
- `system.prop`: `ro.hardware.gatekeeper=mt6797` was already correct.
- `goodix/vendor/{lib,lib64}/hw/gatekeeper.mt6797.so`: already shipped.

On the device (until the next build is flashed), the same can be tested by
pushing the impl .so to /system/vendor/lib64/hw/ and re-adding the manifest
entry. NOTE: any lockscreen credential enrolled while the software
gatekeeper was active must be re-enrolled after switching to HW - a HW
verify of a software-enrolled handle fails (different token format).

If the HW gatekeeper path works (verify succeeds, logcat shows no "falling
back to software"), the fingerprint enroll token becomes TEE-signed and the
Goodix TA "token authenticate failed" should disappear. If it does not, the
remaining variable is inside the tlTeeGatekeeper TA interaction, traceable
with the same tools (strace + MobiCore dmesg logger).

### Fingerprint event delivery: the MIUI gf lib never starts its receiver (2026-11-29, deep trace)
After the gatekeeper fix above, the Goodix TA accepted enroll (token
authentication passed - the MobiCore dmesg logger showed
`[GF_TA][gf_ta_enroll] exit, err:0` and `onEnrollResult(rem=11..0)` in
logcat), but the Settings UI still showed nothing. A full runtime trace
(strace of goodixfingerprintd, the @2.1-service and fingerprintd, plus the
MobiCore TEE logger and REA/Ghidra analysis of the MIUI blobs) pinned the
break inside the MIUI Goodix userspace stack:

1. The daemon (goodixfingerprintd) produces results and sends them via
   binder to the registered IGoodixFingerprintDaemonCallback.
2. The gf lib (gf_fingerprint.default.so) loads, `set_notify` stores the
   wrapper's callback correctly (verified: `stored=wrap_notify OK`), but
   the lib NEVER calls BpGoodixFingerprintDaemon::init() (no reference to
   the symbol in the binary; at runtime the HAL service has a single
   thread - no daemon event receiver). init() is what creates the receiver
   thread and registers the callback proxy with the daemon.
3. Calling init() from the wrapper with a fake callback crashes in
   RefBase::incStrong (sp<> needs a real RefBase object); the gf lib's own
   GoodixFingerprintDaemonCallbackProxy is internal and not reachable.
4. GoodixBinderDiednotify::binderDied (REA pseudocode) only rebinds
   g_service - it never re-registers the callback, so a daemon restart
   also breaks delivery until the HAL service is restarted.

Status: fingerprint enroll/verify now pass the TEE (gatekeeper HW +
token auth OK - the original 1058/00000422 is GONE), but the MIUI gf lib
event receiver is never started, so results never reach the framework.
The remaining work is to start that receiver (call init() with the gf
lib's own proxy, or patch the gf lib), which needs the MIUI source or a
binary patch - not possible from the wrapper alone. Pattern/PIN (HW
gatekeeper) and dual-SIM are fully working in the tree.

### Fingerprint receiver: gf lib init path is broken on 8.1 (2026-11-30, patch attempt)
After the gatekeeper fix, enroll passes the TEE (`err:0`, `rem=11..0`) but
results never reach the UI. REA + strace + LD_PRELOAD hook experiments
showed:
- The gf lib creates GoodixFingerprintDaemonCallbackProxy (hook on its ctor
  fires) but NEVER calls setDevice() or BpGoodixFingerprintDaemon::init()
  on it - the daemon event receiver thread is never started.
- Calling init() from the proxy ctor hook crashes in
  BpGoodixFingerprintDaemon::init()+148 (sp<> on a not-yet-fully-
  constructed proxy / null g_service).
- Calling setDevice()+init() from a setDevice hook is impossible: the gf
  lib never calls setDevice either.
- The gf lib's GoodixBinderDiednotify::binderDied only rebinds g_service,
  never re-registers the callback.
Conclusion: the MIUI gf lib's init path is incomplete for Android 8.1
(MIUI 7.1 lib on 8.1). A binary patch adding setDevice+init at the right
point (after open, with a fully constructed proxy) is the remaining
option, but every attempt so far crashed - the lib needs its source or a
careful Ghidra patch. Pattern/PIN (HW gatekeeper) and dual-SIM are fully
working; fingerprint is blocked at this last userspace step.

### Fingerprint HAL 2.1 full implementation (2026-11-30, WORKING)
The fingerprint UI delivery is fixed by a full HAL 2.1 implementation
(`device/xiaomi/nikel/goodix/fingerprint/`) that talks to the Goodix
daemon via `libgoodixfingerprintd_binder.so` - no gf lib 2.0 wrapper, no
LD_PRELOAD hook:
- `fingerprint.goodix.so` (HIDL 2.1 `IBiometricsFingerprint`) + service
  `android.hardware.biometrics.fingerprint@2.1-service.goodix` (links the
  HAL .cpp directly, `registerAsService`).
- `get_daemon()`: dlopen the gf lib, read its `HMI` global (the
  `hw_module_t`), call `HMI.methods->open()` - this runs the gf lib's
  internal `getService()` (which crashes if called in isolation) and
  creates the `BpGoodixFingerprintDaemon` + callback proxy + setDevice.
  Then read `g_service`/`g_device` globals.
- `setNotify()`: register a REAL local binder callback with the daemon and
  start the libbinder thread pool (see the next section for the full
  reconstruction of the daemon callback protocol).
- `forward_notify()`: converts incoming daemon callback events
  (`fingerprint_msg_t`: enroll/removed/authenticated/acquired/error/
  enumerated) to the HAL 2.1 `IBiometricsFingerprintClientCallback`
  (onEnrollResult/onRemoved/onAuthenticated/onAcquired/onError/
  onEnumerate).
- Preload `libkeymaster_messages.so` (RTLD_GLOBAL) before the binder lib -
  `libkeymaster1.so` needs its symbols.
### Fingerprint UI delivery FIXED: daemon callback reconstructed (2026-11-30, FINAL)
The MIUI `GoodixFingerprintDaemonCallbackProxy` (C1Ev) approach never
delivered events: it is a remote-proxy style object whose `asBinder()`
returns null, so `BpGoodixFingerprintDaemon::init()` sent
`writeStrongBinder(null)` and the daemon stored a NULL callback - events
were logged by the daemon but never transacted (proven by a BRK patch on
`BnGoodixFingerprintDaemonCallback::onTransact` that never fired). A
plain `BBinder` subclass crashed in `IInterface::asBinder` (vtable
mismatch - `init()` requires an `IInterface`-derived object).
The fix is a full reconstruction of the daemon callback interface in the
tree (`IGoodixFingerprintDaemonCallback.h`), reverse-engineered from
`libgoodixfingerprintd_binder.so` (no public source exists - checked
GitHub):
- descriptor `android.hardware.fingerprint.IGoodixFingerprintDaemonCallback`
  (string literal at .rodata 0x27598).
- 9 methods / transaction codes 1..9 from the mangled symbols and the
  jump table in `BnGoodixFingerprintDaemonCallback::onTransact`
  (@ 0x12248): 1 onEnrollResult(devId, fid, gid, remaining),
  2 onAcquired(devId, info), 3 onAuthenticated(devId, fid, gid, hatLen,
  hat[hatLen]), 4 onError(devId, error), 5 onRemoved(devId, fid, gid),
  6 onEnumerate(devId, fids[], gids[], count), 7 onTestCmd, 8 onHbdData,
  9 onHbdKey. Each handler does `checkInterface` first.
- `GoodixCallback : BnGoodixFingerprintDaemonCallback` (a REAL local
  `BBinder` with a valid `IInterface` base) overrides the methods and
  forwards to `forward_notify()`; `BnInterface<IGoodixFingerprintDaemon-
  Callback>::onAsBinder()` returns the local binder so
  `init(g_service, &sp<>)` gives the daemon a valid handle.
- `setNotify()` calls `android::ProcessState::self()->startThreadPool()`
  after `init()` - the main thread serves /dev/hwbinder only, a libbinder
  looper thread (`Binder:<pid>_1`) is required to receive the daemon's
  transactions.
Verified on device (full chain): framework sees `Fingerprint HAL id: 256`,
`set_notify_callback` OK, `setActiveGroup(0, /data/system/users/0/fpdata)`
ret=0, enroll shows UI progress
(`callback: enroll fid=... rem=11..0`), unlock works
(`authenticate -> onTransact code=3 -> authenticated fid=... ->
notify: authenticated`), fingerprints persist in
`data/system/users/0/settings_fingerprint.xml`.
`ro.hardware.fingerprint=goodix` (build.prop). The old
`fingerprint.mt6797` wrapper + `gf_init_hook.so` are no longer loaded.

### IMEI on 15.1 (known limitation)
`iphonesubinfo` on 8.1 has no getMeid; slot 1 returns the same IMEI as slot
0. MIUI shows the same (IMEI empty until the nvdata SELinux label fix:
`chcon -R u:object_r:nvdata_file:s0 /nvdata` from TWRP). After a data wipe
the label fix must be re-applied.
## 13. Ghost touch on capacitive nav keys fixed via TP debounce (2026-11-30)
Symptom: recent/home/back ghost-presses whenever the modem scans (after
boot, airplane mode toggle, cell reselect). Reproduced on LOS 15.1 with
the same signature as the LOS 14.1 investigation: real kernel touch
events (getevent) at fixed key-zone coordinates x=160/540/920 with
y=2100 (out of range, ABS_Y max is 1920), 8-10 ms pulses, starting
<1 s after the modem re-scan. The stock FocalTech panel (ft5x0x,
tpd_firmware_version=0,0 - firmware not readable, replacement panel)
emits these; `tpd_em_debounce_time` was 0, so they passed straight
through to the virtualkeys mapping (virtualkeys.mtk-tpd maps
MENU@160/HOME@540/BACK@920 at y=2100).
Fix: `init.nikel.rc` sets `tpd_em_debounce_time 30` on boot (raised from
20 ms after an occasional longer ghost slipped through). Verified on
device: airplane toggle with 149 radio URCs -> 0 ghost events (baseline:
6 ghosts); real home press (271 ms) and swipe (145 ms) still pass.

## 14. Accelerometer offset fixed: clear BMI160 HW offset + ignore HAL NVRAM cali (2026-11-30)
Symptom: accelerometer read a constant offset of ~(8.6, 0.4, 7.5) m/s² on
top of gravity (magnitude 19.2 instead of 9.8, wrong for every
orientation); the same chip under MIUI showed only an axis swap with
correct magnitude. Root cause was two layers, both in the BMI160 stack:
1. The vendor driver defines SW_CALIBRATION, so
   BMI160_ACC_ResetCalibration() never wrote the hardware offset
   registers (0x71-0x77, accel x/y/z + enable bits; the values are
   NVM-backed images that survive power cycles). Stale offsets from the
   MIUI calibration were applied to every sample.
2. The MTK sensor HAL restores an accelerometer calibration from NVRAM
   ("NVRAM: write calibration done") and pushes it into the driver via
   WriteCalibration; that stored calibration was written while the phone
   was not flat, so it offsets every sample by up to ~1g.
Fix (kernel overlay patch 0015-nikel-bmi160-reset-hw-offset.patch):
ResetCalibration always zeroes the full 0x71-0x77 block, and
WriteCalibration discards HAL calibration writes (dat = 0). Verified on
device: flat on the table now reads (-0.55, 0.17, 10.15) m/s² (was
(8.6, 0.4, 17.1)); reference phone reads (-0.15, 0.03, 9.50).

## 15. Compass 180 degrees wrong fixed: yas537 identity axis conversion (2026-11-30)
Symptom: the compass pointed roughly opposite to the real heading (yaw
~158-180 degrees off) while a reference phone facing the same direction
was correct. The YAS537 magnetometer driver takes its axis conversion
from the device tree `cust_mag@0 direction = <0x2>`, and in
hwmsen_get_convert() direction 2 is sign(-,-,+) - a 180 degree rotation
about Z. The yamaha537 is mounted in the standard orientation, so the
conversion must be the identity (direction 0).
Fix (kernel overlay 0016-nikel-mag-direction-identity.patch): the DT
direction is set to 0 and yas537.c forces the identity conversion
regardless of the DT value. Verified on device: the rotation vector is
now ~identity when the phone faces the same direction as the reference
phone, and the compass heading matches.

## 16. No 3G/LTE, stuck on EDGE fixed: enable RIL LTE support + radio capability switch (2026-12-02)
Symptom: mobile data only ever attached on GSM/EDGE even though both SIM
slots and the network support LTE (SIM1 Telkomsel 2G/3G/LTE, SIM2 2G/LTE).
Root cause is two-layered, both in the vendor RIL:
1. `librilutilsmtk.so` exports `isLteSupport()` which is literally
   `atoi(property_get("ro.boot.opt_lte_support", "0"))`. nikel's LK does
   not pass that property, so `isLteSupport()` returned 0 and the RIL only
   ever sent `AT+ERAT=2,0` (2G-only) - the modem never scanned 3G/LTE.
2. With `ro.telephony.disable_rc_switch=true` the framework's radio
   capability switch was a no-op (the SHIFT RIL "fails" the requests when
   `isLteSupport()` is 0, and the retries keep the radio off). That also
   made the framework filter the preferred network type 9 (global) down to
   0 because the modem's advertised RAF (65544) has no LTE bit in AOSP's
   encoding.
Fix (device tree only, no RIL blob change):
- BoardConfig.mk: add `androidboot.opt_lte_support=1` to
  BOARD_KERNEL_CMDLINE (androidboot.* arg, kept within the LK budget) so
  `ro.boot.opt_lte_support=1` and `isLteSupport()` returns 1.
- system.prop: `ro.telephony.disable_rc_switch=false` so the capability
  switch runs; with `isLteSupport()=1` the requests now succeed
  ("Already in requested configuration") and the framework negotiates the
  LTE-capable RAT (RIL sends `AT+ERAT=6,4`).
Verified on device: `gsm.network.type=Unknown,LTE`, data
`IN_SERVICE` on `14(LTE)`, ccmni0 gets an IP and 8.8.8.8 pings 3/3.
Requires a boot.img rebuild (cmdline) plus the system.prop change.

## 17. Fingerprint broken after kernel rebuild fixed: restore goodix pinctrl/IRQ in DT (2026-12-02)
Symptom: after a kernel rebuild the fingerprint stopped working - the HAL
returned SYS_EINVAL (-22) and `startAuthentication failed` in a loop.
Root cause: the goodix fingerprint HAL opens /dev/goodix_fp, created by the
goodix kernel driver. The driver's GF_IOC_INIT needs an IRQ, but the live DT
node `soc/fingerprint@` (compatible mediatek,goodix-fp) had lost its
pinctrl/interrupts, so gf_irq = 0, GF_IOC_INIT failed, and the daemon's
GF_IOC_REMOVE deleted /dev/goodix_fp. The HAL then could not open it and
g_service stayed NULL.
The kernel tree is re-extracted on every build, and the base
SHIFT5me_mt6797.dts has a bare `goodix_fp: fingerprint@ { compatible = ... }`
with no pinctrl; the pinctrl states live in SHIFT5me.dts (not compiled for
nikel), so the accel/mag kernel rebuild silently dropped them.
Fix (kernel overlay 0017-nikel-fingerprint.patch): the
`goodix_fp: fingerprint@` node gets pinctrl-names/pinctrl-0..5
(fingerprint_irq, miso_spi, miso_pullhigh, miso_pulllow, reset_high,
reset_low), interrupt-parent=<&eintc>, interrupts=<86 1>, debounce=<86 0>,
and the pinctrl states are added under &pio. Verified on device: /dev/goodix_fp
is created, the HAL opens it, and enroll/unlock work again.

## 18. Fingerprint still fails after pinctrl fix: GPIO86 IRQ conflict with nikel_fpc_irq (2026-12-02)
Symptom: after 0017 the goodix HAL got further (gf_hal_device_open reached
get_fw_info/reset_chip/download_cfg) but GF_IOC_INIT still failed with
"GF_IOC_INIT ioctl failed" and /dev/goodix_fp was removed.
Root cause: two drivers claim the same GPIO86 IRQ. The goodix fingerprint
node (soc/fingerprint@) has interrupts=<86 1>, and the FPC1145 helper
nikel_fpc_irq (soc/fpc_interrupt@0, added by 0012) also has
interrupts=<86 1> and fpc,irq-gpio=<&pio 0x56 0x0>. /proc/interrupts shows
"mt-eint 9 fpc_irq" already held by nikel_fpc_irq, so the goodix driver's
request_threaded_irq(86) returns EBUSY and GF_IOC_INIT fails.
Fix (merged into kernel overlay 0017-nikel-fingerprint.patch): set
soc/fpc_interrupt@0 status="disabled" so nikel_fpc_irq no longer claims
GPIO86; the goodix driver then owns the IRQ and GF_IOC_INIT succeeds.
(0017 and the former 0018 are now one fingerprint patch; 0018 is now the
volume-wake kpd patch.)
(The FPC1145 is not present on this unit; the goodix sensor is the one that
responds to the HAL.)

## 19. LTE/4G missing from "Preferred network type" dropdown (2026-12-02)
Symptom: Settings > Mobile networks > Preferred network type only lists 3G and
2G for both SIMs, no LTE/4G, even though the modem registers and camps on LTE
(gsm.network.type=LTE, mRilDataRadioTechnology=14(LTE)). After the user set the
3-card to 3G (mode 0) and the card had no 3G, it fell back to 2G and LTE could
not be re-selected because the option is absent.
Root cause: the dropdown is built by com.android.phone.MobileNetworkSettings
(packages/services/Telephony). For a GSM phone it picks the entries array based
on R.bool.config_enabled_lte; that bool is declared false in
packages/services/Telephony/res/values/config.xml, so it selects
enabled_networks_except_lte_choices (no LTE/4G entry). The modem and the RIL are
fine - preferred_network_mode is already 9 (LTE_GSM_WCDMA_AUTO) for all slots.
Fix (device overlay): overlay/packages/services/Telephony/res/values/config.xml
sets config_enabled_lte=true, so the list is built from
enabled_networks_choices / enabled_networks_4g_choices and LTE/4G reappears.
(An earlier attempt to override gsm.baseband.capability was reverted: the RIL
advertises the modem capability, not that property, so it had no effect.)

## 20. Hotspot / WiFi tethering missing from Settings (2026-12-02)
Symptom: no "Hotspot & tethering" entry in Settings > Network & Internet, so the
WiFi hotspot could not be enabled.
Root cause: the AOSP default config_tether_wifi_regexs is empty and the device
overlay did not set it. ConnectivityManager.isTetheringSupported() therefore
returns false, and TetherPreferenceController.isAvailable() hides the entry.
The MTK WiFi driver (CONSYS_MT6797) brings the softAP up on wlan0 (no separate
hostapd service; wifi.interface=wlan0), so the regex must match wlan0.
Fix (device overlay): overlay/frameworks/base/core/res/res/values/config.xml
sets config_tether_wifi_regexs to ap\\d (the MTK softAP comes up as ap0, not
wlan0), plus config_tether_usb_regexs=rndis\\d and
config_tether_bluetooth_regexs=bnep\\d/bt-pan/bt-dun (values mirror the
known-good nikel device tree). isTetheringSupported() becomes true and the
"Hotspot & tethering" menu appears; the hotspot can then be turned on.

## 21. Enable optional features via device overlay (2026-12-02)
Added to overlay/frameworks/base/core/res/res/values/config.xml:
- config_enableMultiUserUI=true + config_multiuserMaximumUsers=4
- config_enableWifiDisplay=true (Miracast/Cast)
- config_defaultNotificationColor=#ff00ff00, LedOn=500, LedOff=2000
Added to overlay/lineage-sdk/lineage/res/res/values/config.xml:
- config_deviceHardwareWakeKeys=64 (volume rocker wakes; power key failing)
Kernel (overlay 0018-nikel-kpd-volume-wake.patch): the MTK kpd driver
(drivers/input/keyboard/mediatek/kpd.c) never registered a wakeup source and
disabled the keypad on suspend (kpd_pdrv_suspend -> enable_kpd(0)), so volume
keys could not wake from deep sleep. The patch adds
device_init_wakeup(&pdev->dev, true) + device_init_wakeup(&input->dev, true)
and keeps the keypad enabled during suspend. Volume up/down now wake the device.
LED notification/charging already enabled via config_deviceLightCapabilities=11.
Not enabled (verified unsupported / not present):
- config_show_camera_laser_sensor: no laser/ToF (vl53) sensor on nikel. The
  rear S5K3L8 has PDAF (phase detection), which is a sensor-driver feature and
  works automatically - it is NOT the laser-sensor bool.
- config_wifi_wakeup_available: the MTK WiFi driver exposes no wakeup
  (wlan0 device power/wakeup empty), so WiFi wake-on would not function.
- config_supportDoubleTapWake (DT2W): removed. The framework flag was set, but
  the MTK power HAL does not implement setFeature(DOUBLE_TAP_TO_WAKE) (no-op),
  and the glance_gesture driver requires the SCP DSP + firmware, which is not
  present on this device. See section 26.

## 26. Double-tap to wake (DT2W) not feasible on this ROM (2026-12-05)

Tried to enable DT2W (config_supportDoubleTapWake). The framework flag and the
Settings.Secure double_tap_to_wake=1 were already set, and the DT has
glance_gesture@0 / wake_gesture@0 nodes, but the feature cannot work:
- The MTK power HAL (vendor.mediatek.hardware.power@1.1-service) does not
  implement setFeature(POWER_FEATURE_DOUBLE_TAP_TO_WAKE) - the binary has no
  reference to it, so the framework's nativeSetFeature is a no-op.
- The mediatek,glance_gesture driver (situation/glance_gesture) is not built
  (MTK_GLGHUB=n) and, even if enabled, it requires the SCP sensor hub
  (sensor_get_data_from_hub(ID_GLANCE_GESTURE)) and MTK_TINYSYS_SCP_SUPPORT.
- The SCP is a MediaTek DSP that needs firmware, which is not present on this
  device (vendor from SHIFT does not ship it).
So enabling the kernel configs alone would not help. Removed
config_supportDoubleTapWake from the framework overlay (it only caused a no-op
call and a false impression that DT2W was enabled).

## 22. Custom boot animation from a video (2026-12-05)

Replaced the stock story boot animation with a custom 9.8 s seamless loop
rendered from a 1080x1920 30 fps MP4. Installed via the existing
`TARGET_BOOTANIMATION` in BoardConfig.mk (bootanimation/bootanimation.zip).

Two non-obvious pitfalls that made the first attempts look like a slideshow
(images flashing in random order, not smooth):

1. Frame format / rate: this device's bootanimation is tuned for **JPEG frames
   at 15 fps, 1080x1920** (the stock zip is JPEG @ 15 fps). 1080x1920 PNG
   frames (~650 KB each) are too heavy to decode at 30/20 fps during boot
   (CPU ~1.2 GHz, `interactive`), so frames were dropped. Lowering PNG fps did
   not help because the bottleneck was PNG decode, not the content rate.
   Fix: render JPEG frames (`ffmpeg -vf fps=15 -q:v 4`) and set
   `desc.txt` to `1080 1920 15`.

2. Frame file names must be **zero-padded** (`000.jpg`, `001.jpg`, ...).
   bootanimation sorts entries alphabetically, so `1.jpg, 10.jpg, 100.jpg...`
   played out of order (looked like random stills). Zero-padded names sort
   correctly.

desc.txt used:
    1080 1920 15
    p 0 0 part0

Build on the device for testing:
    adb root && adb remount
    adb push bootanimation.zip /system/media/bootanimation.zip
    adb shell chmod 644 /system/media/bootanimation.zip
    adb reboot

## 23. 1 GB swap (zram) for the 2 GB RAM variant (2026-12-05)

nikel has a 2 GB RAM variant (MemTotal ~2.7 GB) that can get tight. Added a
1 GB compressed RAM swap via zram in rootdir/fstab.mt6797:

    /dev/block/zram0  none  swap  defaults  zramsize=1073741824

Why zram and not a disk swap file:
- /data is encrypted (FDE, `encryptable=.../metadata`), so a swap file there
  is not viable (it would live inside the encrypted partition and could not be
  enabled before /data is decrypted).
- There is no free partition for a dedicated swap partition, and repartitioning
  is unsafe (the forbidden bootloader/modem/NVRAM partitions are adjacent).
- zram is the standard Android swap: LZ4-compressed pages in RAM
  (CONFIG_ZRAM=y, CONFIG_ZRAM_LZ4_COMPRESS=y). 1 GB zram typically holds
  ~2-3 GB of data, so it is faster and flash-friendlier than disk swap.

init (fs_mgr) reads `zramsize=` and sets /sys/block/zram0/disksize, then
runs mkswap + swapon. Verified manually: `echo 1073741824 >
/sys/block/zram0/disksize; mkswap /dev/block/zram0; swapon /dev/block/zram0`
shows 1048572k swap in /proc/swaps.

Correction (2026-12-21): the fstab entry alone never activated zram at boot.
Android 8.1's `mount_all` explicitly skips swap entries (fs_mgr.cpp:
"Skip swap and raw partition entries"); swap entries are handled only by
`fs_mgr_swapon_all()`, invoked by the init command

    swapon_all /fstab.mt6797

and no rc file called it, so /proc/swaps stayed empty and
/sys/block/zram0/disksize stayed 0. The earlier verification was manual
only (kernel support), not boot activation. Fix: run `swapon_all` right
after `mount_all` in rootdir/init.mt6797.rc `on fs`. It must be there (not
in init.nikel.rc `on fs`, which is imported before init.mt6797.rc and can
run before /system is mounted) because mkswap lives in /system/bin and is
only available after mount_all. The init binary already contains the
swapon_all builtin, so only the rc line is needed. init.mt6797.rc is part
of the boot ramdisk, so the fix takes effect in the next boot image/ROM
build.

Verified (2026-12-21): repacked the release boot image's ramdisk with only
this rc change and temporary-booted it on the BOE unit (`fastboot boot`):
sys.boot_completed=1, `/proc/swaps` shows `/dev/block/zram0 partition
1048572 0 -1`, `/sys/block/zram0/disksize` = 1073741824, SwapTotal 1048572
kB. Note mkswap logs a cosmetic permissive audit denial (toolbox reading
ram_device) because SELinux is permissive; it still works.

## 24. Off-charging (KPOC): no battery UI, device heats up (2026-12-05/06)

Symptom: with the device powered off and the charger plugged in, the MI boot
logo appears and stays (no charging animation). Worse, the device gets hot in
this state.
What was tried (all documented so nobody repeats it):
1. AOSP `service charger` (as root): it launches, inits the display and healthd
   reports charging, but it draws to the MTK triple-buffered fb0 (virtual_size
   1088x5760 = 3 x 1920) and the image is never scanned out, so the screen is
   blank. The AOSP charger is not compatible with this MTK framebuffer.
2. MTK `kpoc_charger` from the SHIFT5me base ROM (native mt6797, Android 8.1),
   with its libshowlogo.so / libsysenv_system.so. It detects charging correctly
   (usb/online=1, ADC_Charger_Voltage ~4850 > 2499) but then crashes with
   SIGSEGV inside libshowlogo while building the render surface (MTK
   gralloc/fb0 incompatibility in charger mode). init restarts it every ~5 s,
   and that crash/restart loop keeps the SoC and display busy, which is what
   heats the device.
3. Adding a /logo symlink and the logo fstab entry did not help (the crash is
   the gralloc render surface, not the logo data).
4. The Sony mt6757 kpoc_charger (from another device) must NOT be used - it is a
   different chipset and segfaults immediately.
Final decision: disable KPOC entirely so a powered-off device + charger boots
straight to Android (no stuck logo, no heat). Set off-mode-charge=0 in the LK
env via /proc/lk_env (the MTK sysenv driver, backing store = the para
partition, mmcblk0p2):
    echo off-mode-charge=0 > /proc/lk_env      # root, once
This is the same fix used on LOS 14.1 and it is PERMANENT (LK reads the para env
with a valid CRC; a raw dd to para is overwritten by LK, but /proc/lk_env is
not). rootdir/init.nikel.rc also re-applies it on every boot
(`on boot: write /proc/lk_env off-mode-charge=0`) so it survives a fresh para /
anyone else's build. With off-mode-charge=0 the device boots normally to the
homescreen when charged while off; charging still works (the PMIC charges
regardless of the OS). The kpoc_charger / blank_backlight service definitions are
kept but `disabled` (not started), so the KPOC animation can be re-enabled later
by setting off-mode-charge=1 and starting kpoc_charger.
Note: do NOT try to make SELinux Enforcing on this build - it was developed in
Permissive and the vendor MTK sepolicy is incomplete; `setenforce 1` causes an
OOM/panic reboot (wpa_supplicant retry loop). Stay Permissive. This is a minor
feature - every other hardware/firmware bug is fixed and verified.

## 25. SD card not detected: msdc1 probe fails on missing insert_cfg pinctrl (2026-12-05)

Symptom: an inserted microSD card was not readable - no /storage/sdcard1, no
mmcblk1 in /proc/partitions, only mmc0 (internal eMMC) in /sys/class/mmc_host.
The card itself was fine; the SD host controller never probed.
Root cause: the mtk-msdc driver (drivers/mmc/host/mediatek/mt6797/msdc_io.c)
requires a pinctrl state named "insert_cfg" for removable hosts (pdev->id==1,
host_function==MSDC_SD) to put the card-detect pin in EINT mode. The nikel.dts
msdc1@11240000 node only had the MTK-specific pinctl/pinctl_sdr* properties and
no pinctrl-names, so pinctrl_lookup_state(pinctrl, "insert_cfg") failed and
probe returned -1 ("Cannot find pinctrl insert_cfg!"). Other MT6797 devices
(e.g. SHIFT5me.dts) define pinctrl-names="default","insert_cfg" plus the
mmc1_ins_cfg node; nikel was missing both.
Fix (kernel overlay 0019-nikel-msdc1-insert-cfg.patch): add
pinctrl-names="default","insert_cfg" with pinctrl-0/pinctrl-1 to the msdc1 node
and add the mmc1_pins_insert_default / mmc1_pins_insert_cfg pinctrl nodes under
&pio (card-detect GPIO67 as EINT6, matching the cd-gpios=<&pio 0x43 0x0> and
msdc1_ins@0 interrupts=<0x43 0x8>). Verified the DTS compiles (DTC nikel.dtb).

Follow-up: with probe fixed the card was detected (mmcblk1, 31GB) but every read
timed out (CMD13 error -110) because the node forced SDR104 @ 200MHz. The same
0019 patch now also drops the sd-uhs-sdr12/25/50/104 modes and lowers
max-frequency to 50MHz (0x2faf080), forcing plain high-speed so the card can be
read. (If 50MHz is still marginal, drop to 25MHz / 0x17d7840.)

## 27. exFAT SD card support (2026-12-05)

With the msdc1 fix (0019) the card is detected and readable at 50MHz, but the
stock SHIFT kernel has no exFAT driver (only FAT/VFAT/MSDOS), so Android reports
the volume "unmountable" and offers to format. The card is exFAT (LABEL="disk",
32GB) with important data - do NOT format.
Fix (kernel overlay 0020-nikel-exfat.patch): add the Samsung exfat-linux driver
(fs/exfat/, already 3.18-adapted, taken from the sibling
android_kernel_xiaomi_nikel tree) and wire it in:
- fs/Kconfig: source "fs/exfat/Kconfig"
- fs/Makefile: obj-$(CONFIG_EXFAT_FS) += exfat/
- nikel_defconfig: CONFIG_EXFAT_FS=y
Also enabled NTFS (CONFIG_NTFS_FS=y; driver already in fs/ntfs/) in the same
0020 patch, so exFAT, NTFS and FAT32 (CONFIG_FAT_FS/VFAT already on) are all
readable.
Note: the MTK vold mounts exFAT as filesystem type "sdfat" (not "exfat"), so the
driver's file_system_type.name was changed to "sdfat" to match; without this vold
fails with "failed to mount ... No such device" (request_module fs-sdfat).
Verified: fs/exfat/ compiles cleanly (LD exfat.o) and 0020 applies on a pristine
tree. After rebuild the exFAT card mounts and the data is accessible.

## 28. Bootloop on Tianma-panel units: kernel had only the BOE LCM driver (2026-12-13)

Symptom: a 3/32 unit clean-flashed (Format Data, no mods) reboot-loops at the
Mi logo in early boot; TWRP stays usable (GitHub issue #3).
Log: at 0.575 s `disp_lcm_probe` reports
`FATAL ERROR!!! LCM Driver defined in kernel(nt35532_fhd_boe_vdo_lcm) is
different with LK(nt35596_fhd_tianma_phantom)`, `plcm is null`, then
`Internal error: Oops: 96000044` in `dpmgr_path_get_last_config` and
`Kernel panic - not syncing: Fatal exception`. MobiCore/TEE loads fine at
0.197 s, so this is not a TEE, data or flashing problem.
Root cause: stock MIUI supports three panel names on nikel (verified as
strings in the lk.bin and kernel of both 9.3.21 and V10.2.1.0 fastboot
images): `nt35532_fhd_boe_vdo_lcm` (BOE), `nt35596_fhd_tianma_phantom`
(Tianma) and `nt35596_fhd_tianma_phantom_2` (Tianma board revision, picked
by boardid in LK). Our build forced the single BOE LCM
(CONFIG_CUSTOM_KERNEL_LCM in nikel_setup_and_build.sh), so with one driver
compiled, disp_lcm_probe's strcmp against the LK name fails, returns NULL,
and the display path panics on the null handle.
Fix: build both LCM drivers
(`CONFIG_CUSTOM_KERNEL_LCM="nt35532_fhd_boe_vdo_lcm nt35596_fhd_tianma_phantom"`),
register the Tianma ops a second time under the `_2` name (overlay 0021 +
extended 0001), and let the multi-driver branch of disp_lcm_probe select by
the LK name (kernel cmdline `lcm=1-<name>`). Both drivers register the same
`nikel-lcm-gpio` platform driver; the second registration fails with -EBUSY
(-16), which is harmless — the owning driver serves the shared pins.
Note: overlay patches 0017/0020 are trimmed to the hunks not already present
in the long-lived kernel tree (0017: nikel.dts FPC-disable only, the
SHIFT5me.dts goodix_fp hunk is already applied manually and that DTS is not
compiled for nikel; 0020: defconfig EXFAT/NTFS only, fs/exfat + Kconfig +
Makefile edits are already in the tree). The setup script stays repeatable
on this tree because it re-copies the overlay defconfig/DTS each run.
Verified: the triple-name kernel boots the BOE development unit (temporary
fastboot boot: boot_completed, lockscreen rendered, /proc/tp_info BOEN
ft5346, no FATAL lcm errors); a Tianma-only test kernel booted the reporter's
Tianma unit to the homescreen. Still to confirm by testers: the triple kernel
on a Tianma unit, and any `nt35596_fhd_tianma_phantom_2` unit.

## 29. Left capacitive key opens Menu: mtk-tpd.kl missing (2026-12-21)

Symptom: a short press on the left capacitive key opened Menu/overflow and a
long press opened Recents, even though Settings > Buttons was set to "Recent
apps switcher". Reported by masuinqqq-source on issue #3.

Root cause: the touchscreen input device is `mtk-tpd` and it reports key code
139 for the left key through `/sys/board_properties/virtualkeys.mtk-tpd`.
Android resolves key codes for an input device through
`/system/usr/keylayout/<device name>.kl`. There was no `mtk-tpd.kl`, so the
device fell back to `Generic.kl`, where 139 = MENU. The correct mapping
(139 = APP_SWITCH) already existed in `mtk-tpd-kpd.kl`, but that file belongs
to the separate `mtk-tpd-kpd` input device, which never sends this event.

Fix: ship `keylayout/mtk-tpd.kl` with the same mapping as
`mtk-tpd-kpd.kl` (139 = APP_SWITCH, 172 = HOME, 158 = BACK) and install both
from `device.mk`:

    PRODUCT_COPY_FILES += \
        device/xiaomi/nikel/keylayout/mtk-tpd-kpd.kl:system/usr/keylayout/mtk-tpd-kpd.kl \
        device/xiaomi/nikel/keylayout/mtk-tpd.kl:system/usr/keylayout/mtk-tpd.kl

Workaround for an already-installed build (root): copy
`/system/usr/keylayout/mtk-tpd-kpd.kl` to
`/system/usr/keylayout/mtk-tpd.kl`, chmod 644, reboot. Verified: short press
on the left key opens Recents and the mapping survives reboots.

## 30. FT5346 touch loses reports after screen lock/unlock (2026-12-21)

Symptoms (issue #3, kar-jel and masuinqqq-source): after the phone has been
used for a while, dragging app icons becomes laggy/sticky, fast typing
sometimes produces the secondary number/symbol of a key (e.g. R -> 4), and
touch can feel dead until a reboot. The stock MIUI ROM on the same units does
not do this.

Root cause: the vendor resume path power-cycled the controller (regulator
off, reset pulse) and then wrote a partial register set (0xD0..0xD8, 0xA5)
instead of replaying the probe initialization. The FT5346 did not return to
its normal reporting state, so after the first screen cycle the panel
stopped/lost reports. The suspend path also powered the controller down, so
every resume depended on that broken re-init.

Fix (kernel overlay `0022-nikel-ft5346-touch-keep-powered.patch`):
- Keep the controller powered and in its working mode across suspend/resume.
  Suspend only releases fingers and disables the IRQ; resume re-enables the
  IRQ and re-applies cover mode. No reset, no power cycle, no partial
  register writes.
- Keep the existing falling-edge EINT (`interrupts = <85 2>` in the DTS and
  `IRQF_TRIGGER_FALLING` in the driver). We evaluated xzyylx00's level-low +
  mask change: on the BOEN unit here the controller holds INT/GPIO85 low at
  idle (TD_STATUS=0), so level-low re-interrupts continuously (~25 kHz) and
  starves the touch thread. Edge-falling is what this hardware actually
  drives; it was verified with a full touch session, not just a boot test.
- Drop the dead `FG_charging_status` / `charging_flag` block. Nothing sets
  the variable after the resume rewrite, so it could only write 0x8B with a
  stale value.
- Quiet the per-event `[B]...` `printk` spam to `pr_debug`; it filled dmesg
  during normal use.

Overlay `0023-nikel-hps-four-little-core-floor.patch` additionally floors HPS
at 4 little cores / 0 big cores, so the UI and the touch thread are not
starved when PPM asks for a single core at idle.

Verification on the BOEN FT5346 unit, fw T0.0 (kernel #52):
- boot IRQ count 0, EINT8 `mask:0 pol:0 deb:128 us sens:0(edge)`;
- unlock by pattern, tap, swipe/drag, 4-finger multi-touch and several
  screen-off/on cycles all work;
- `getevent` shows continuous ~10 ms position updates; `/proc/interrupts`
  grows only while a finger is on the panel and stays constant at idle;
- no IRQ storm, no `[DBG]`/`[EICDBG]` debug output.

Still to confirm by testers: FT5346 units with fw `T0.a` (kar-jel) and
Tianma-panel FT5346 units (masuinqqq-source). A boot-only test image with
this kernel is provided in issue #3; the ROM ZIP still contains the old
kernel until the next build.

## 31. 3.5 mm headset never detected (2026-12-26, issue #5)

### Symptoms
- Plugging a wired headset into the 3.5 mm jack changes nothing: no
  headphone icon, audio keeps playing on the speaker, no headset
  microphone or remote buttons.

### Root cause — two independent defects, both required

**1. Kernel: ACCDET was built for the PMIC EINT path.**
`nikel_defconfig` inherited `CONFIG_ACCDET_EINT_IRQ=y` (PMIC EINT) from
`SHIFT5me_defconfig`. nikel's jack detection is wired to the **AP EINT**
instead: GPIO92/EINT92, level-low, 256 ms debounce, pinctrl state
`state_eint_as_int` (the `&accdet` node in `nikel.dts`). Proof from
stock: the MIUI 9.3.21 boot image carries the identical DTB node, and
the stock kernel contains `accdet-eint`, `accdet_setup_eint` and
`accdet set EINT finished` (a PMIC-EINT build logs `DCC EINT func`
instead). With the PMIC path selected, `accdet_setup_eint()` is never
compiled, GPIO92 stays unclaimed (`MUX UNCLAIMED`), no IRQ is requested
and ACCDET reports nothing when the jack state changes. Before the fix
`/proc/interrupts` had no `accdet-eint` entry at all.

Fix: `CONFIG_MTK_ACCDET=y`, `CONFIG_ACCDET_EINT=y`,
`# CONFIG_ACCDET_EINT_IRQ is not set` in the overlay defconfig (also
documented in `nikel_defconfig.changes.md`). The kernel side was verified
against the stock kernel and DTB before building.

**2. Framework: ACCDET's input switch events were ignored.**
MTK's accdet reports the plug state as input switch events
(`SW_HEADPHONE_INSERT` / `SW_MICROPHONE_INSERT` / `SW_JACK_PHYSICAL_INSERT`
on the ACCDET input device; the driver is built with
`JUST_INPUT_NO_SWITCH 0`, so there is no `/sys/class/switch/h2w` node).
AOSP's `WiredAccessoryManager` only consumes input switch events when
`config_useDevInputEventForAudioJack` is true (AOSP default false);
otherwise it looks for the h2w switch node and gives up with
"This kernel does not have wired headset support". The device overlay
never set the flag, so `InputManagerService` silently dropped the ACCDET
switch events and the framework never told AudioService about the jack.

Fix: the device overlay
(`overlay/frameworks/base/core/res/res/values/config.xml`) sets
`config_useDevInputEventForAudioJack` to true.

Note: a runtime resource overlay (RRO) can NOT deliver this flag —
`InputManagerService` and `WiredAccessoryManager` read it once while
system_server is still starting, before RROs are applied to the system
process. The flag has to be baked into framework-res via the device
overlay (which is what the fix does).

### Verification (BOE unit, kernel #53 + rebuilt framework-res, 2026-12-26)
- Kernel: `dmesg` shows `accdet set EINT finished, accdet_irq=399,
  headsetdebounce=256000`; `/proc/interrupts` has an `accdet-eint` line
  whose counter increments on plug/unplug; pin 92 is claimed as `func1`;
  `/sys/bus/platform/drivers/Accdet_Driver/state` toggles 0/1;
  `getevent -S /dev/input/event0` shows the headphone/mic/jack switch
  bits.
- Framework: `logcat` shows `mUseDevInputEventForAudioJack=true` and
  `notifyWiredAccessoryChanged: bits=SW_HEADPHONE_INSERT
  SW_MICROPHONE_INSERT` -> `MSG_NEW_DEVICE_STATE` ->
  `headsetName: connected`.
- Audio: `dumpsys audio` shows
  `setWiredDeviceConnectionState(WIRED_HEADSET, DEVICE_STATE_AVAILABLE)`,
  Telecom enters `QuiescentHeadsetRoute`, and audio routes to the
  headset and back to the speaker on unplug. Confirmed working on the
  reporting unit (issue #5).

### Test image for other units
`nikel_build/nikel-boot-headset-test.zip` carries the kernel side of the
fix (Image.gz-dtb md5 `2b04c1e53339718cf5c93720dc019f2d`). On the
20261206 ROM the Android UI will still not react to the headset (the
framework flag is missing in that build) — the image proves the kernel
side only, with the dmesg/procfs checks above. Full detection ships with
the next ROM build, which bakes in both the kernel and the overlay flag.

## 32. Goodix GT915L touch units: touch and capacitive keys dead, boots to homescreen (2026-12-28)

**Symptom (reported before issue #3 existed):** on the 20261206 ROM the
unit boots all the way to the homescreen but the touch panel and the 3
capacitive keys never respond. The same unit works on MIUI and on the
LineageOS 14.1 build. The reporter's own investigation identified the
touch IC as Goodix; the reporter later became unavailable to test, so no
Goodix unit has been verified on this fix yet.

**Root cause: nikel shipped with (at least) three touch ICs, and our
kernel built only one driver.** The stock Xiaomi kernel (bd54, 3.18.M2+,
2019-04-19 — the same binary the LineageOS 14.1 build ships as
`prebuilt/kernel`) compiles FOUR touch drivers: the FocalTech FT5x0x and
FT5346 drivers (strings: `boen:Ft5346`, `Checksum FT5X26`,
`focaltech_ctl/ex_fun/flash`), a Goodix GT9XX driver (`==== GT9XX config
init value====`, `GTP-ERROR ... burn_dsp_isp`, plus `915L`/`GT915L` —
the Goodix units use a GT915L) and an Atmel maXTouch driver
(`mtk-tpd: Atmel I2C Touchscreen Driver`, `atmel_mxt_ts T100 touchscreen`,
built from
`.../nikel-mm-stable-build/kernel-3.18/drivers/input/touchscreen/mediatek/mxt308u/atmel_mxt_ts.c`).
Xiaomi's released nikel kernel source (which our ft5346 port came from)
contains only the FocalTech FT5346 driver, so the other two went
unnoticed when we rebuilt on the SHIFT base. The hardware evidence was
in the board description all along: `nikel.dts` (copied verbatim from
the stock DTB) declares three touch candidates on I2C1 — `cap_touch@38`
(FocalTech), `atmel_cap_touch@4a` (Atmel MXT308U), `gt_cap_touch@5d`
(Goodix GT915L) — all `status = "okay"`.

**Fix (kernel only): enable the Goodix GT9XX driver that already ships
in SHIFTPHONES' MT6797 tree** (`drivers/input/touchscreen/mediatek/
GT9XX_hotknot_phone/`, the same Goodix SDK lineage as the stock bd54
driver — probe strings and the 0x5d I2C address match) alongside our
FT5346 port:

- `CONFIG_TOUCHSCREEN_MTK_GT9XX_HOTKNOT_PHONE=y` (plus the string
  configs `GT9XX_FIRMWARE="firmware_default"`,
  `GT9XX_CONFIG="config_default"` that the driver Makefile uses for its
  include paths).
- Every write path stays OFF: `GTP_DRIVER_SEND_CFG`, `GTP_AUTO_UPDATE`,
  `GTP_HEADER_FW_UPDATE`, `GTP_CUSTOM_CFG`, `GTP_COMPATIBLE_MODE`,
  `GTP_CREATE_WR_NODE`, `GTP_ESD_PROTECT` — the driver never writes
  firmware or config to the IC; it uses the factory configuration
  stored inside it (same policy as the FT5346 port). This also keeps
  the 878 KB Goodix firmware header out of gt9xx_update.o (its include
  is guarded).
- New file `include/linux/rtpm_prio.h` (taken from Xiaomi's released
  nikel kernel source): the driver's touch thread sets its RT priority
  to `RTPM_PRIO_TPD`; SHIFT's tree has no such header. Self-contained,
  no config dependencies.
- Kernel overlay patch
  `0025-nikel-goodix-gt9xx-second-source.patch` (driver fixes needed to
  build this never-compiled path):
  - `gt9xx_dt_match` rebound from `mediatek,cap_touch` (the FocalTech
    node) to `mediatek,gt_cap_touch` (the Goodix node, i2c 0x5d). Found
    on the maintainer's FT5346 unit before shipping the test image:
    dmesg showed every Goodix probe failing at addr 0x38 and zero at
    0x5d — the IC would never have been reached. The FT5346 driver owns
    `cap_touch@38`; the capacitive keys, EINT 85, rst-gpio 68 and the
    1080x1920 resolution all come from the shared `touch@` node read by
    the tpd core, so no other dts change is needed.
  - `GTP_MAX_WIDTH`/`GTP_MAX_HEIGHT` defined (1080/1920) in
    `include/config_default/gt9xx_config.h` — the "driver not send
    config" fallback path referenced them but no tree defined them
    (that path had evidently never been compiled by anyone).
  - `gtp_enter_sleep`: `int ret` guarded under
    `CONFIG_GTP_POWER_CTRL_SLEEP` (-Werror unused-variable; the #else
    path declares its own).
  - Three colliding globals renamed with a `gtp_` prefix
    (`gtp_touch_irq`, `gtp_tpd_int_gpio_number`,
    `gtp_tpd_rst_gpio_number`) — both drivers defined
    `touch_irq`/`tpd_int_gpio_number`/`tpd_rst_gpio_number` and could
    not link together.

**Probe order (why FT5346 units stay safe):** the GT9XX driver registers
first (Makefile order), so its doomed 0x5d probe — including the
reset-line toggle it does at probe start ("GTP RESET!", the shared
rst-gpio 68) — completes before the ft5346 driver binds and initializes
the IC. On Goodix units the probe at 0x5d succeeds immediately and the
tpd core stops at the first loaded driver. Cost: ~1.5 s of failed-probe
retries at boot on FT5346 units, after which touch initializes normally.

**Verification:**
- Maintainer's FT5346 unit (BOE panel, fw T0.0), kernels #54 and #55 via
  fastboot boot: touch and capacitive keys work, no regression. Kernel
  #55 dmesg shows the intended sequence — Goodix registers first
  (0.70 s), toggles the reset line once (1.27 s), fails cleanly at addr
  0x5d (5 retries + one power-cycle loop, "tpd registration fail" at
  2.76 s), and the tpd core switches to the FT5x0x driver (4.52 s) which
  binds with zero failed transfers.
- No Goodix unit verified yet (the reporter became unavailable). The
  driver is believed to accept the GT915L: the stock bd54 driver uses
  the identical probe test (`GTP_REG_HW_INFO : %08X`, `GTP i2c test
  failed time %d.`) and it works on GT915L units, and the accepted
  HW-info value 0x00900600 is a family constant (five Goodix drivers in
  the SHIFT tree use the same value).
- First GT915L unit to boot the next ROM (or the test image
  `nikel_build/nikel-boot-goodix-test.zip`, Image.gz-dtb md5
  `18ababf8f3b6ef3592c3b70443478011`) should report the dmesg
  `GT9XX Version ID` lines — they document the exact IC model and
  firmware, and confirm or refute the above.

**Notes:**
- Atmel MXT308U units (the third stock touch IC) remain unsupported:
  Xiaomi never released the `mxt308u` driver — it exists only in their
  internal build tree (path above) and is absent from the released
  nikel source, MiCode's hennessy-l-oss, the Meizu MX6/ALPS MT6797
  trees and SHIFTPHONES' tree. A unit that boots with dead touch and
  whose dmesg shows BOTH probes failing (FT5346 at 0x38 and GT9XX at
  0x5d) is an Atmel unit by elimination; that is the signal to port
  the driver (mido-n-oss has Xiaomi's `atmel_mxt_ts.c` as a reference)
  with a real tester available.
- The stock bd54 driver carries a Xiaomi gesture customization
  (`liml_gtp ...` strings, double-tap wake on MIUI) that the SHIFT
  driver does not have. Gesture support is deliberately out of scope.
- If a GT915L unit needs a config write after all (touch dead or
  coordinates wrong), the fallback is `GTP_DRIVER_SEND_CFG` with a
  config dumped from that unit's IC — not enabled by default.

## 33. IR blaster dead on every app: the blob speaks bd54's protocol, our kernel speaks the released driver's (2026-12-29)

**Symptom:** IR blaster does nothing on the 20261206 ROM — tested with
`com.matanyamin.sassintvremotecontrol` (Daikin AC Remote) against a real
Daikin AC. The same app, same phone, same AC works on MIUI and on the
LineageOS 14.1 build. Every transmit looks healthy in the logs and the
framework logs `ConsumerIrService: Error transmitting: -1` after each one.

**The stack on 15.1:** app → `ConsumerIrService` (system_server, validates
every slice > 0) → JNI `halTransmit` → `android.hardware.ir@1.0`
(HIDL, Lineage's passthrough wrapper) → `ir@1.0-service` →
`hw_get_module("consumerir")` → `vendor/lib64/hw/consumerir.mt6797.so`
(MIUI blob) → `/dev/irtx` (kernel `mt_irtx`). The kernel side was
verified present first and is fine: `CONFIG_MTK_IRTX_SUPPORT=y`, the
`irtx@1101d000` node with `pinctrl-1 = irtx_gpio_led_set` (gpio135 mode
5 = IRTX_OUT), `/dev/irtx` appears as `crw-rw---- system system`, and
the driver narrates its full transmit sequence under dynamic debug.

**Root cause 1 — the wire format. Our kernel's driver is NOT the driver
the blob was built for.** The kernel contains the *released* MediaTek
`drivers/misc/mediatek/irtx/mt6797/mt_irtx.c` — byte-identical apart
from cosmetics between SHIFTPHONES' tree and Xiaomi's released nikel
source (verified by diff). It does not parse its input at all: it DMAs
the `write()` buffer to the PWM and streams it **raw, one bit per
microsecond** (PWM memory mode `HDURATION = LDURATION = 25` at 26 MHz),
and the IRTX hardware block passes that baseband to the LED. The
`msleep(count * 8 / 1000)` in the driver is exactly "count×8 bits =
µs" — the formula only makes sense for a 1 µs/bit stream. The carrier
must therefore already be IN the bitstream.

The stock **bd54** kernel (the 14.1 prebuilt) contains an UNRELEASED
later version of the same driver with a duration parser on top (the
`zly*` debug strings; see the 14.1 BUGFIXES §33 native-prober
investigation: bd54 accepts duration-per-u32 and synthesises the
carrier itself, and rejects bitmasks). MIUI's Oreo-era HAL blob sends
exactly that: decompiling `consumerir.mt6797.so` shows
`write(fd, pattern, pattern_len << 2)` — raw durations — plus a
*hardcoded* `0` in its `transmit for 0 uS` log (which is why every
transmit logged `0 uS` all day: no total is computed at all; the
input pattern was healthy the whole time). Durations fed to the
released driver are streamed as baseband garbage; the AC sees nothing.

**How the correct format was found (and proven):** patterns were
captured by enabling the blob's own debug
(`setprop irtx.hal.log.enable 1` — it dumps the app's pattern[]),
replayed with a freestanding AArch64 prober (raw syscalls, built with
the kernel Linaro toolchain, the same technique as the 14.1
investigation) directly to `/dev/irtx`, with the AC as the detector:

- candidate A, marks as constant-on baseband (`1` bits for every µs of
  each mark) → AC ignores it (constant light is not a carrier);
- a second phone's camera confirmed the output path: all-0 → dark
  (baseband non-inverted, bit 1 = LED on), all-1 → glow, 13-on/13-off
  square → glow;
- candidate R, **carrier synthesised in the baseband**: inside every
  mark, alternate h bits on / h bits off with h = round(1e6/(2f))
  (13/13 at 38 kHz → 38.46 kHz) → **AC responds** (power ON),
  reproduced later with a single-candidate rerun (power OFF);
- candidate S, one bit per carrier cycle (bd54's internal format:
  ceil(d·f/1e6) one-bits per mark) → not the one (R answered first).

The HAL now expands the pattern exactly like candidate R: element 0 is
a mark, marks carry the square wave, spaces are zero bits, LSB-first
one bit per µs. `msleep(count*8/1000)` then equals the true emission
time (plus the fixed 100 ms), so nothing is truncated.

**Root cause 2 — the return value.** The blob returns the byte count on
a successful write. Lineage's `android.hardware.ir@1.0-impl` does
`return mDevice->transmit(...) == 0;` — any non-zero is failure, hence
`Error transmitting: -1` on every transmit. The HAL now returns 0 on
success.

**Root cause 3 — the struct ABI (this one bit twice).** The ROM's
impl binary reads its function pointers at
`close@0x70 / transmit@0x78 / get_num_carrier_freqs@0x80 /
get_carrier_freqs@0x88` — the **Xiaomi** `consumerir_device_t` layout
(10 extension pointers between `hw_device_t` and `close`, the standard
`hw_device_t.close` at 0x18 left NULL, struct size 0xb8), not the
upstream one at 0x20/0x28/0x30. Recovered from two directions: the
blob's `open()` raw assembly stores and the impl's own call sites
(Ghidra decompiler output on both). The first interim HAL built with
the upstream layout passed registration (open only fills memory) and
then died on `getCarrierFreqs` calling a NULL pointer — and every
subsequent IR use **aborted system_server** through libhidl's
`return_status::assertOk()` on the dead HIDL proxy. Two lessons are
now encoded in the repo:

- the device-tree `consumerir/` carries its own
  `include/hardware/consumerir.h` with the Xiaomi layout, and its
  `Android.mk` puts that directory FIRST on `LOCAL_C_INCLUDES` so it
  wins over the tree's header;
- **never replace `consumerir.mt6797.so` (or kill `ir@1.0-service`)
  on a live system and let apps touch IR — reboot instead.**
  `ConsumerIrService` caches its HIDL proxy from boot with no death
  notification; a killed service turns the next transmit into a
  system_server SIGABRT (framework restart), as tombstones 40–43
  document.

**Fix (userspace only — no kernel change at all; the overlay, defconfig
and dts were already correct):**

- new `consumerir/` module in the device tree, built from source as
  `consumerir.mt6797` (32+64 bit) and added to `PRODUCT_PACKAGES` in
  `device.mk`;
- the two MIUI blobs removed from `proprietary-files-nikel.txt`;
- no sepolicy additions: the ROM boots permissive and `/dev/irtx` is
  already `system:system 0660` (the HAL service runs as `user system`);
  policy gets written from denials later per the sepolicy README.

**Verification (maintainer's unit, 2026-12-29, kernel #55):**
`service call consumer_ir 3` returns all six carrier ranges through the
full stack (that exact path crashed the first interim build);
`transmit()` through the stock Daikin app turned a real Daikin AC ON and
later OFF, end to end; the `Error transmitting: -1` log is gone; no
tombstones since. The interim freestanding `.so` (same encoding and
ABI, raw syscalls) was validated live the same day and remains on the
maintainer's phone until the next ROM build ships the source version.

## 34. SIM 2 loses signal after every airplane-mode cycle (2026-12-29)

**Symptom:** after turning airplane mode on and then off, SIM 2 never
regains signal — it stays "out of service" with an empty operator name
and radio technology "Unknown" until the phone is rebooted. SIM 1 always
recovers within seconds. Only a reboot restores SIM 2. Stock MIUI does
not show this on the same hardware, modem firmware and RIL binaries.

**The radio stack on this ROM:** app → AOSP telephony
(`com.android.phone`/RILJ) → `ril-proxy` (RFX, the MediaTek
proxy that RILJ's sockets connect to) → `mtkrild` (the legacy
MediaTek daemon) → RILMUXD → ccci → modem. All three native
pieces are the stock MIUI vendor blobs.

**What actually happens (live capture, 2026-12-29, kernel #55 ROM
20261206):** the airplane-mode cycle is driven by `setRadioPower`
for both phones, and mtkrild actively maintains
`persist.radio.airplane_mode_on` (verified: it flips 0→1→0 with the
toggle — it is not a leftover from another ROM). On exit:

- radio state reaches `RADIO_ON` for both slots and SIM 2 is
  re-detected perfectly (`GET_SIM_STATUS`: CARDSTATE_PRESENT, USIM,
  APPSTATE_READY) — the card is fine;
- SIM 1's stack re-registers in ~4.5 s (`REG_HOME` on GSM) and
  the framework's registration polls are answered;
- SIM 2's stack never registers: the modem only reports
  `NOT_REG_MT_SEARCHING_OP` once at the radio-on instant, then goes
  silent — no registration-progress URCs ever arrive for slot 1
  (SIM 1 gets its burst; the framework stops polling SIM 2 because
  there is nothing to poll);
- from the first second after radio-on, rild re-posts
  `RIL_UNSOL_RESET_ATTACH_APN` (the modem asking the AP to
  reset/re-supply the attach APN) roughly every 110 ms —
  2,866 of them in five minutes, i.e. a permanent attach-reset storm.
  The proxy cannot forward this URC: `radioService[1]->
  mRadioIndicationMtk == NULL` (AOSP registers no MediaTek HIDL
  indication), so the framework never learns the modem is stuck;
- rild's **DynamicSBP** engine additionally spins:
  `DynamicSBP-detectSBPId-1: start!! → SIM is ready, start to query
  IMSI → rerty [sic] to query MCC/MNC → executeDynamicSBP-1: Retry it
  later...` every ~100 ms forever. It waits for MCC/MNC (i.e. a
  registered network) to re-decide the SIM-based protocol profile,
  but the stack it should configure cannot register — a deadlock.

**Root cause:** the stock MediaTek RIL's flight-mode-exit bring-up for
the second radio is a handshake with the MediaTek telephony framework
(MAL/Rfx world on MIUI). Lineage's AOSP telephony has no counterpart
for those MediaTek-extension messages, so the second radio's stack
comes up without a valid configuration, attach resets forever and
never registers. A cold start of the RIL stack never touches this
path — which is why every reboot is fine.

**Hypotheses tested live and rejected** (one variable at a time, each
with a fresh APM cycle and full radio-log capture):

- `persist.radio.apm_sim_not_pwdn=1` (present in the stock MIUI
  build.prop, missing from ours): no fix. It does change rild's
  behaviour (the DSBP loop starts ~8 s after radio-on instead of
  ~176 s), confirming the SIM itself was never the problem — the
  deadlock waits for *registration*, not for the card;
- `persist.radio.mtk_dsbp_support=0`: DynamicSBP stops logging
  entirely, but the attach-reset storm and the dead SIM 2 remain.
  The DSBP loop is a symptom, not the cause;
- `ril.flightmode.poweroffMD=0` (APM via modem function-off instead
  of a full modem power cycle): dmesg confirms the modem is no longer
  power-cycled at the toggle (`clk_buf_set_by_flightmode` transitions
  only, no ccci power ioctls) — and SIM 2 still dies the same way.
  BOTH APM exit paths are broken; the bug is not in the
  modem-reboot recovery specifically;
- the attach-APN/data theory: enabling mobile data mid-storm produced
  **zero** `SET_INITIAL_ATTACH_APN` requests from the framework (AOSP
  DcTracker sends none without an active data call), and a clean boot
  registers SIM 2 on LTE with data off anyway — the modem does not
  need the framework's IAPN. Not the mechanism.

**The decisive positive experiments (same day, live):**

1. restarting `mtkrild` alone recovers SIM 2 (it re-initialises both
   radios like at boot, DynamicSBP never even runs) — but leaves SIM 1
   dead instead: the warm proxy suppresses the radio-state update for
   slot 0 (`RpRadioCtrl: radio State: 0 -> 10, STATUS_KEY_REQUEST_
   RADIO_POWER = false not update to RILJ`), so the framework never
   re-polls SIM 1. Restarting rild alone just moves the outage;
2. restarting `ril-proxy` AND `ril-daemon-mtk` (proxy first — boot
   order) recovers **both** SIMs within ~60 s, from the broken state,
   without rebooting Android. Repeated, always clean.

**Fix (userspace init only, no kernel change):** `init.mt6797.rc` now
restarts both services exactly once whenever the modem reports leaving
airplane mode:

```
on property:persist.radio.airplane_mode_on=1
    setprop nikel.apm.ril_restart_armed 1

on property:persist.radio.airplane_mode_on=0 && property:nikel.apm.ril_restart_armed=1
    setprop nikel.apm.ril_restart_armed 0
    stop ril-proxy
    stop ril-daemon-mtk
    start ril-proxy
    start ril-daemon-mtk
```

The arming flag avoids a false restart at every normal boot: the
second trigger only fires after a real 1→0 transition (init evaluates
property triggers on set events; at boot `nikel.apm.ril_restart_armed`
is unset, so a boot with airplane mode off never fires it, while a boot
*into* airplane mode arms it and the first exit recovers normally).

**Test image:** `nikel-boot-apm-test.img` (kernel #55 + this init
trigger; byte-identical otherwise to the running boot) was flashed by
the maintainer on 2026-12-29 and **validated end to end**: after an
airplane-mode on/off cycle both SIMs re-registered automatically
within about a minute, without rebooting Android. The mechanism had
also been validated beforehand by restarting the two services
manually from the broken state (both SIMs re-registered within ~1
minute, every time). The trigger ships with the ROM from the next
build; until then the same recovery can always be triggered by hand:
`stop ril-proxy; stop ril-daemon-mtk; start ril-proxy; start
ril-daemon-mtk`.

**Also documented for the record:** a full prop diff against the
device's own stock MIUI (`nikel_build/stock-3x64/system/build.prop`,
MIUI V10.2.2.0) showed 12 stock radio props missing from our
system.prop (gemini block, `ril.current.share_modem=2`,
`ro.mtk_external_sim_support=1`, `ro.mtk_sim_hot_swap_common_slot=1`,
`ro.gemini.smart_sim_switch=false`, `persist.radio.apm_sim_not_pwdn=1`,
etc.) plus two non-stock extras we carry
(`ro.mtk_ril_mode=c6m_3rild` from the 14.1 C2K era,
`persist.radio.mtk_ps3_rat`). The four APM-relevant ones were tested
individually (see above) and none is the cause; the rest are left
untouched deliberately — they are init-time constants and cannot
explain "boot works, APM exit breaks". `ro.mtk_srlte_support=1`
(stock but verified on 14.1 to hang MD1 boot at stage S2) stays out.

## 35. Miracast (Wi-Fi Display) verified against a Windows 11 sink (2026-12-29)

**Status before:** the README listed Miracast/Cast as untested. Nothing
on the ROM was changed for this — the section records the verification
and the evidence, so the "untested" row can be justified.

**Test rig:** nikel as the Miracast *source*, a Windows 11 laptop as
the *sink* (Settings → System → Optional features → "Wireless
Display", then the built-in **Connect** app). No Chromecast/Google
Cast involved — the native AOSP Cast path was exercised:
Settings → Connected devices → Cast.

**What the logs show (system + main buffers, full session captured):**

- discovery: the sink appears in the Cast menu scan as `5EG7602GPQUUL`
  and AOSP's `WifiDisplayController` connects the P2P group with the
  SINK as group owner (the phone gets 192.168.137.247, the Windows
  ICS subnet; `groupOwnerIntent: 0`);
- the AOSP `WifiDisplaySource` (frameworks/av, an RTSP *server*) then
  listens on 192.168.137.247:7236, the sink connects as the RTSP
  client, and the WFD session negotiates **1280 x 720 @ 30 fps,
  H.264 (AVC Baseline, Level 4.1 per ACodec), AAC audio**, and no
  content protection ("Sink does not support content protection" —
  no HDCP);
- the encoder is the stock MTK blob via the passthrough OMX service:
  `makeComponentInstance(OMX.MTK.VIDEO.ENCODER.AVC)`,
  `setupAVCEncoderParameters [profile: Baseline] [level: Level41]`,
  `setupVideoEncoder succeeded` — no encode errors during the
  sessions.

**Result:** two sessions, both fully functional — the phone's screen
mirrored on the laptop **with AAC audio playing from its speakers**
(confirmed by the maintainer). The second session ran smooth for
3.5 minutes and ended with the sink sending `PAUSE` then `TEARDOWN`
(the maintainer Alt-Tabbed away — Windows' Connect app tears the
session down when its window loses focus, which is expected Windows
behaviour, not a phone fault). The first session was reset by the
peer after ~36 s with some visible stutter (TCP RST, `Recv failed./
Connection reset by peer`, no error anywhere on the phone side);
the framework's retry logic reconnected cleanly. Most likely that
was P2P/STA channel concurrency settling (the phone was associated
to the home AP at the same time).

**Upstream blemish noticed (not fixed, no functional impact):** in
the retry churn right after a peer RST, AOSP logs
`F/WifiDisplaySource: WifiDisplaySource.cpp:236 CHECK_EQ(mState,
AWAITING_CLIENT_CONNECTION) failed: 7 vs. 1` — a fatal-level CHECK
in the teardown race inside frameworks/av's wifi-display source. No
tombstone followed and the media process kept running; the retry
then completed. Left as-is: patching frameworks/av for a cosmetic
state-machine race is out of scope.

**Practical notes for anyone repeating the test:**

- Windows 11 does not ship the receiver: install the "Wireless
  Display" optional feature first, then open the Connect app and
  keep it focused;
- keep WiFi on; an AP connection is not required, and disconnecting
  the AP helps if the first seconds stutter (channel concurrency);
- the MTK-era props in system.prop (`ro.mtk_wfd_support=1`,
  `wfd.dummy.enable=1`, `wfd.iframesize.level=0`) are inert on AOSP —
  nothing needed to be changed for this to work.

**Remaining:** a real smart TV / dongle test is still pending; the
row is marked ✅ with that caveat in the README table.

## 36. FM radio: the in-tree FMRadio app brought up on the MT6631 (2026-12-29)

**Status before:** no FM app in the build. device.mk carried a "Later"
note claiming "MTK FMRadio needs libfmjni, not in Lineage 15.1" — that
assessment was wrong: `packages/apps/FMRadio` (the AOSP sprout app)
ships its own MTK library source under `jni/fmr`, whose Android.mk
builds `libfmjni` from `fmr_core.cpp`, `fmr_err.cpp`, `libfm_jni.cpp`
and `common.cpp`.

**The hardware chain was already in place:**

- kernel: `CONFIG_MTK_FMRADIO=y`, `CONFIG_MTK_FM_CHIP="MT6631_FM"`; the
  WCN chip identifies itself ("detect 6631 chip", WCN CHIP ID 0x6797);
- firmware already in `/vendor/firmware`: `mt6631_fm_v1_patch.bin`,
  `mt6631_fm_v1_coeff.bin`, `fm_cust.cfg` (band 87.5–108 MHz);
- device node: `init.mt6797.rc` does `mknod /dev/fm c 193 0`, but with
  mode `0660 media:media`, which locked the app out (see below).

**Root causes found and fixed:**

1. **RegisterNatives table mismatch.** MTK `libfmjni` registers more
   natives than the AOSP app declares; `JNI_OnLoad` fails unless the
   Java class declares every entry. Added the 8 registration-only
   declarations to `FmNative.java` (`readRssi`, `stereoMono`,
   `setStereoMono`, `readCapArray`, `readRdsBler`, `emcmd`, `emsetth`,
   `getHardwareVersion`). The M-era MIUI blob registers all 24 entries,
   the in-tree table registers 16 — the superset declaration covers
   both harmlessly (unregistered natives are never called).
2. **Frequency unit contract.** `libfmjni`'s band lives in 10 kHz units
   (8750–10800) while the app passes MHz at its Java boundary. Measured
   on device: `powerUp`/`tune` expect the app's 100 kHz station units
   (the JNI multiplies by 10 again), so those arguments are scaled ×10
   (`FREQ_SCALE`); `seek()` speaks raw MHz (×100 internally) and
   `autoScan()`/`activeAf()` already return station units —
   `fmr_core.cpp` does `SortData[i].ch /= 10` before filling the scan
   table (the debug log prints the pre-division 10 kHz values, e.g.
   8760 → 876). The contract is identical in the in-tree `jni/fr`
   library and the MIUI V10.2.x blob used for interim validation.
3. **`/dev/fm` permissions.** The app is platform-signed with
   `sharedUserId="android.uid.system"` (uid 1000), so `0660
   media:media` meant EACCES on open. `init.mt6797.rc` now chmods the
   node `0666` (still owned by media).
4. **Hidden-API fallout in O** (app patches): `com.android.internal.R.
   dimen.status_bar_height` in FmScroller → reflection with a 24 dp
   fallback; FmUtils' hidden `StorageManager` calls → public
   `Environment` APIs; `MediaRecorder.AudioSource.RADIO_TUNER` →
   literal 1998. **Do not "fix" `setForceUse`** — the original
   `AudioSystem.setForceUse(FOR_PROPRIETARY = 1 = FOR_MEDIA,
   FORCE_SPEAKER)` speaker toggle works on 8.1: the audio policy
   honors it (proven with dumpsys — the primary mix re-patches to
   `AUDIO_DEVICE_OUT_SPEAKER` and FM follows, because FM audio on
   nikel is the app's software render loop: AudioRecord source 1998
   `AUDIO_DEVICE_IN_FM_TUNER` → AudioTrack on STREAM_MUSIC;
   `config_useSoftwareRenderingForAudio` is true on this device).
5. **CardView — interim-build artifact only.** The ROM build merges
   `android-support-v7-cardview` via the app's Android.mk, so
   favorite cards work out of the box. A manual aapt/javac/dx pipeline
   must merge the cardview res (`--extra-packages`, `--auto-add-overlay`,
   two `-S` dirs) and dex the prebuilt jar itself, otherwise
   `FmScroller$FavoriteAdapter` crashes with `ClassNotFoundException`
   (first `android.support.v7.widget.CardView`, then
   `android.support.v7.cardview.R$styleable` if the res merge is
   skipped) the first time a favorite is rendered. Not part of the
   patch set; recorded for the interim build recipe.

**Validation (2026-12-29, maintainer's unit):** power up + tune (89.3 MHz
audible through the earphone — the cable is the antenna), auto-scan
finds 16 stations, seek up/down, earphone↔speaker toggle both ways
(earphone stays plugged as the antenna), favorites add/remove without
crash. Interim vehicle: platform-signed /data APK
(`nikel_build/nikel-fmradio-interim.apk`) running the MIUI V10.2.x
`libfmjni.so` blob; its unit contract was measured and matches the
in-tree source, so the same patch set applies. The ROM build compiles
`jni/fmr` from source and needs no blob.

**Open items:**

- scan threshold: the sweep misses some weak stations that tune and
  play fine (maintainer's 89.3/90.1/103.0/106.2 set). The vendor
  `fm_cust.cfg` scan threshold (−296) is stricter than MIUI's
  `/system/etc/fmr/mt6631_fm_cust.cfg` (−250); the MIUI file is not
  shipped (licensing). Workaround: tune manually and favorite.
- RDS PS/RT display and AF following (`activeAf`) never exercised
  end-to-end.
- FM recording (FmRecorder) and the BT-A2DP speaker path untested.

**Integration recipe (all in this repo):** apply
`patches/packages/apps/FMRadio/0001-nikel-fm-radio.patch` with
`git apply` inside `packages/apps/FMRadio` (the build script's
`extract` step does this), `device.mk` adds `PRODUCT_PACKAGES +=
FMRadio`, `init.mt6797.rc` chmods `/dev/fm` 0666. The first ROM build
that includes them ships FM out of the box.

## 37. The 20261229 ROM bootlooped at the MI logo: nikel's LK truncated androidboot.selinux=permissive off the kernel command line (2026-12-30)

**Symptom:** the first build that carried FM radio (and IR, and
opt_sim_count) hung at the MI logo and the phone heated up - init was
alive and endlessly re-spawning services that could not start.

**What the pstore console of the failed boot showed:** hundreds of
`avc: denied { execute_no_trans } ... permissive=0` lines against every
vendor binary (`cannot execve('/vendor/bin/...'): Permission denied`
for audio, sensors, thermal, GPS, goodix fingerprint, ...), services
"without a SELinux domain" being killed, surfaceflinger dying on a
denied /proc/ged read, cameraserver segfaulting in a loop. The ROM had
booted **enforcing** although this device tree is an empty-policy
permissive bring-up.

**Root cause:** nikel's Marshmallow LK keeps only ~100 characters of
the boot image's kernel command line - a constraint this tree already
knew and documented (that is why all other ro.boot.opt_* modem options
live in init.nikel.rc). The opt_sim_count commit added +29 characters
in front of androidboot.selinux=permissive and pushed the flag to byte
~114, past the cut. init then saw no androidboot.selinux at all,
defaulted to enforcing, and denied every unlabeled vendor binary.

**Proof (A/B on the flashed device):** shortening the boot image cmdline
to the previously proven shape (bootopt, opt_lte_support,
androidboot.selinux=permissive, buildvariant - ~106 chars, same kernel,
same ramdisk, same system) booted permissive immediately; the full
139-character cmdline bootlooped. The sepolicy and init binaries inside
both boot images are byte-identical.

**Fix:** androidboot.selinux=permissive is now the first argument after
bootopt (always inside the budget), and androidboot.opt_sim_count moved
out of the command line into init.nikel.rc
(`setprop ro.boot.opt_sim_count 2`) next to the other ro.boot.opt_*
modem options.

**Rule for future changes:** every new kernel command line argument
must be checked against the ~100 character LK budget - anything past
it is silently dropped. Test long command lines with
`fastboot boot <image>` before flashing.

## 38. /dev/fm was 0660 again on the built ROM: ueventd's vendor rule overrules init's chmod (2026-12-30)

**Symptom:** the ROM's init.mt6797.rc does `chmod 0666 /dev/fm`
(section 36), but the freshly flashed system still showed
`crw-rw---- media media` - FMRadio (uid system) could not open the
node.

**Root cause:** the /dev/fm mode is also defined in the ueventd device
table - root/ueventd.mt6797.rc, which is not ours: the build copies it
from SHIFT's vendor image
(vendor/xiaomi/nikel/proprietary/vendor/ueventd.rc) with the rule
`/dev/fm 0660 media media`. ueventd applies its table on coldboot and
on every later uevent, so it overrules init's chmod.

**Fix:** extract-files.sh now rewrites that one rule to 0666 at extract
time (the same fix-up pattern as the camera blob patches), and fails
the extraction loudly if the vendor file's shape changes unexpectedly.

## 39. FM scan/seek stopped on silent spur comb and missed 106.2 MHz; audio-verified scan/seek, tuned cfg, slider, ROM integration (2026-12-30)

**Symptom:** after section 36's bring-up, an FM scan returned 16-21
"stations" per sweep, most of them silent; 106.2 MHz (clearly audible
by manual tuning) was missing, and the next/previous buttons stopped on
the same silent entries.

**Root cause (measured live):**
- The chip scan is a 100 kHz sweep whose candidate verdict is computed in
  the kernel (`mt6631_fm_lib.c`, `mt6631_soft_mute_tune`) from seven
  register gates: long/short RSSI, PAMD, ATDC, MR, PRX, sync
  (`ATDEV >= ATDC`) and SMG. There is no audio check.
- On nikel, most gates are nearly meaningless; only SMG discriminates,
  and its reading is state-dependent (it lies right after power-up). A
  1.7 MHz spur comb dominates the sweep: 87.6 -> 89.3 -> 91.0 -> 92.7 ->
  94.4 -> 96.1 -> 97.8 -> 99.5 and 98.9 -> 100.6 -> 102.3 -> 104.0 ->
  105.7 -> 107.4. 14 of 19 stable "valid" entries were comb members, and
  their chip metrics often looked better than real stations (e.g. 91.0
  silent: rssi -233 / PAMD -63 / MR 90 vs 97.0 audible: -263 / -35 / 42),
  so threshold tuning alone could not separate them.
- Real stations have sideband leaks on neighbouring channels (89.0,
  89.5, 95.2, 105.5, 106.4, 107.2, ...). Those leak real audio, but
  their RSSI is much weaker (-270..-287) than real stations.
- 106.2 was rejected by different gates on different days: ATDC
  (3445-5986 > 3496), SMG (2067 < 16421), and the hardcoded
  `ATDEV >= ATDC` sync check.

**Fixes (all carried by the ROM build):**
1. **Audio-verified scan and seek** (`patches/packages/apps/FMRadio/0002-audio-verified-scan.patch`).
   After the chip sweep, the app tunes each candidate and measures the
   16-bit RMS of ~200 ms of demodulated audio taken from the existing
   AudioRecord source 1998 (FM_TUNER) software render path (100 ms
   settle, 17600 shorts target, 600 ms timeout, threshold 100). It logs
   `audioVerify: <freq> MHz rms=<value>`. Silent comb entries measure
   9-85; audible stations 920-4312 (106.2: 398-1141; 104.0: 920-2111;
   107.4: 102-113, accepted as an active carrier without programme).
   Seek/next/prev applies the same check and hops in the same direction
   (up to 32 hops, stops on wrap) until the station is audible. The
   measurement fails open (original candidate kept) if tune or audio
   measurement cannot run; an empty result falls back to the raw sweep.
   `FmNative.tune` takes MHz float and `FmNative.seek` takes/returns MHz
   float; the existing `FREQ_SCALE` call sites were left untouched.
2. **Tuned vendor `fm_cust.cfg` at extract time** (`extract-files.sh`).
   `FM_RX_RSSI_TH_LONG`/`SHORT` -296 -> -269 (cuts the -270..-287
   sideband crowd while keeping 97.0 at -269 and 106.2 at -250),
   `FM_RX_SMG_TH` 16421 -> 3000, and `FM_RX_ATDC_TH = 6500` added. The
   kernel reads `/vendor/firmware/fm_cust.cfg` via request_firmware; the
   driver configuration can be live-reloaded with `echo 'fm_cust.cfg' >
   /proc/fm` (bare filename required). extract-files.sh fails loudly if
   the vendor file no longer has the expected key shape.
3. **Remove the hardcoded sync gate** (`android_kernel_xiaomi_nikel/0026-nikel-fm-remove-atdev-sync-scan-check.patch`).
   Drops `&& (ATDEV >= ATDC)` from the valid verdict. Safe now because
   the app's audio verification is the safety net: without it this gate
   removal floods the scan with spur entries; with it 106.2 survives on
   days when `ATDEV < ATDC`.
4. **Manual frequency slider + layout** (`patches/packages/apps/FMRadio/0003-manual-tuning-slider.patch`).
   A SeekBar (87.5-108.0 MHz, 0.1 MHz steps) is created programmatically
   in `favorite_container` (no new resource IDs, so the classes-only
   interim build still works). Dragging previews the frequency in the
   large readout; releasing tunes once; `refreshStationUI` syncs the
   slider after ±0.1, seek and scan. With zero favorites the header max
   height is capped at screen height minus 72 dp (48 dp slider row +
   24 dp gap), so the white strip with the slider is visible immediately
   without swiping. The play/stop FAB is centred on the slider row (top
   = header edge + (48 dp - 64 dp)/2) and the slider reserves 96 dp at
   the right edge (64 dp FAB + 16 dp margin + 16 dp gap), so the two
   share one row without overlapping.

**Validation (2026-12-30, maintainer's unit, interim platform-signed
classes.dex-swapped v6 APK on the live phone):** scan lists 6-8 active
frequencies depending on RF jitter (89.3, 90.1, 97.0 always; 103.0
sometimes absent because its signal is unstable; 104.0/107.4 active
carriers without programme; 106.2 present in every scan). No 20-entry
spur lists, no sideband leaks. Seek stops on 106.2 (logged rms 573) and
hops past silent comb entries. Slider drag/release works; zero-favorite
screen shows the slider immediately at the bottom; with a favorite the
slider and play/stop sit side by side with Favorites below; 0 crashes.
The phone's manual `/system/priv-app/FMRadio` APK push and `/vendor`
cfg edit were only the test vehicle.

**ROM integration:** `device.mk` already has `PRODUCT_PACKAGES +=
FMRadio`; the in-tree `packages/apps/FMRadio/Android.mk` builds it with
`LOCAL_CERTIFICATE := platform`, `LOCAL_PRIVILEGED_MODULE := true`, and
the manifest declares `sharedUserId="android.uid.system"`, so the ROM
installs it as `/system/priv-app/FMRadio/FMRadio.apk`. `nikel_build.sh
extract` applies patches 0001-0003 and the cfg fixup, copies the new
prebuilt kernel, and the kernel overlay applies 0026. Run `extract`
then `build`; no separate APK install is needed.

## 40. ROM build failed: recovery.img too large (2026-12-30)

**Symptom:** `mka bacon` stopped with
`error: recovery.img too large (17123328 > [17301504 - 270336])`.

**Root cause (all numbers measured):**
- The recovery partition is 16777216 bytes (blockdev on the device). The
  build's check multiplies by 33/32 (`image-size-from-data-size`, hence
  the 17301504 in the message) and subtracts a 270336-byte reserve, so
  the image budget is 17031168 bytes.
- recovery.img is the prebuilt kernel + the recovery ramdisk (8359841
  bytes; boot/recovery ramdisks were byte-identical between builds, so
  only the kernel matters).
- The 20261229 build used the 20261226 kernel (8658313 bytes) and its
  recovery.img was 17021568 - 9.6 KB under the budget, already with a
  "approaching size limit" warning.
- The Goodix GT915L second-source touch driver (kernel patch 0025, +
  102 KB, required: the maintainer's unit has the GT915L) made every
  later kernel ~8.76 MB (the FM kernel is 8759446). recovery.img grew
  to 17123328, 92 KB over the budget, and the build stopped.
- The image is also 346 KB bigger than the raw partition, so even a
  relaxed check would not make it flashable.

**Fix:** the ROM zip never writes the recovery partition anyway - the
updater-script only patches system and flashes boot.img and the logo
(see releasetools.py), and TWRP stays installed on the partition - so
the image is a build-graph artifact nobody uses. Its declared
`BOARD_RECOVERYIMAGE_PARTITION_SIZE` is now 32 MiB: that is the
artifact's size budget, not the real 16 MiB partition, and the build
passes again with nothing changing on the phone. Never flash
out/target/product/nikel/recovery.img to the phone - it is larger
than the real partition.

**Post-mortem of the first attempt (`TARGET_NO_RECOVERY`):** setting
`TARGET_NO_RECOVERY := true` does remove recovery.img, but it also
empties `INSTALLED_RECOVERYIMAGE_TARGET`, which skips the whole
recovery section of core/Makefile - including `recovery_fstab :=`.
An empty `recovery_fstab` flips `build_ota_package := false`, the OTA
section never defines `INTERNAL_OTA_PACKAGE_TARGET`, and `mka bacon`
then dies at its last step with `ln -f <empty> <lineage zip>`
("failed to access", ninja: `build bacon: _kati_always_build_`, no
dependencies). In this build system `TARGET_NO_RECOVERY` means "no
OTA zips at all", not "skip the recovery image". Stripping the
ramdisk ELFs is not a way out either: only adbd still carried symbols
(-347 KB raw); sbin/recovery 3.8 MB, sbin/minivold 1.7 MB, init
1.6 MB, sbin/toybox_static 1.4 MB and friends are already stripped and
simply big, so stripping buys ~93 KB of gzip - exactly the overage,
leaving ~1 KB of margin. Too fragile to build on.

## 41. Rear camera: every photo in the AOSP Camera2 app waited 10 s (MTK HAL v1 precapture deadlock) (2026-12-30)

**Symptom:** with the in-tree `com.android.camera2`, every rear-camera
photo took ~10.5 s from shutter to saved file; the front camera was
fast. The third-party camera the maintainer uses was ~1.4 s.

**Measurement (logcat, HAL tags MtkCam/mtkcam-dev1/aaa_state_mgr):**
- Camera2, rear, 6 shots: `takePicture` always ended in
  `ASSERT("CRDISPATCH_KEY:MtkCam: precapture timeout")` after exactly
  10.00 s, then the ZSD capture ran anyway (~0.5 s more).
- Camera2, rear, tap-to-focus first (AF completes, focus callback
  delivered), then shutter: same 10 s timeout. A completed AF does not
  help.
- Third-party app, rear: `takePicture` runs a full AF sweep inside the
  call (`StateCameraPreview -> StateAF -> StatePrecapture`,
  0.7-1.5 s), then the capture passes in ~0.2 s. Total 1.4-1.5 s
  (13 MP JPEG encode ~0.5 s included).
- Front camera (fixed focus, no motor): AF is a no-op (36 ms), capture
  0.8-1.0 s total.

**Root cause (HAL side):** the MT6631-era MTK HAL v1
(`StreamingProcessor::preCapture`, vendor blob) decides "no AF needed
for this capture" for a capture with no AF sweep in flight (timeout
dump: `needAF:0 ... withAE:1 withAF:1 check:0`) and then waits for an
AF-done event that never arrives. The wait hits the hard-coded 10 s
timeout, and only then does the ZSD capture run. (Side note: the flash
manager also logs `EngTab is wrong!` calibration errors; unrelated
with flash off. The front camera in Camera2 has a separate issue: its
shutter button stays disabled - not solved here.)

**First fix attempt (wrong capture path):** the initial patch,
`patches/packages/apps/Camera2/0001-nikel-single-shot-focus-default.patch`
(now removed), changed the app's default focus mode preference from
`continuous-picture` to `auto`, and a follow-up patch tried to issue
the capture right after `autoFocus()` in
`FocusOverlayManager`/`PhotoModule`. Neither had any effect on this
ROM: `OneCameraFeatureConfigCreator` sets `useCaptureModule = true`
on M+ devices, so the photo UI runs `CaptureModule` and the
OneCamera v2 path (`LEGACY_JPEG` on the legacy Camera2 shim). That
path never reads the focus-mode preference, always sets
`CONTROL_AF_MODE_CONTINUOUS_PICTURE` (`BasicCameraFactory`), and its
legacy capture (`SimpleImageCaptureCommand`) sends only a single JPEG
request with no AF trigger. Section 45 has the complete mechanism and
the final fix.

## 42. Hotspot: the 5 GHz band was not selectable in Settings (2026-12-30)

**Symptom:** the hotspot setup dialog's "Select AP Band" spinner
offered only "2.4 GHz Band" (top-level README: "5 GHz not working
yet"). An LOS 14.1 tree for this device had 5 GHz working before, with
fixes that looked unrelated to 15.1 (see "Why the 14.1 fixes do not
carry over" below).

**Root cause (measured on the phone):** Settings gates the band picker
on `WifiManager.isDualBandSupported()`, which is just the
`config_wifi_dual_band_support` resource - AOSP defaults it to false
and the device overlay never set it. Two consequences:

1. `WifiApDialog` (Settings > Hotspot & tethering > "Set up Wi-Fi
   hotspot") logs `WifiApDialog: Device do not support 5GHz  forbid
   5GHz`, loads the `wifi_ap_band_config_2G_only` array and shows a
   single-entry spinner. The country code was present ("ID", from the
   SIM) - only the resource half of the gate was failing.
2. The dialog constructor also overwrites a stored 5 GHz band with 0
   and re-saves it, so a 5 GHz choice could not even survive a
   round-trip.

The Wi-Fi stack itself was fine. With a persisted 5 GHz band (apBand=1
written to /data/misc/wifi/softap.conf as a test), the ROM brought the
AP up on 5 GHz immediately: `SoftApManager: Soft AP is ready for use`,
`hostapd: ap0: AP-ENABLED`, `hostapd_cli status` reporting
`state=ENABLED freq=5805` (channel 161; repeated starts picked
5745/5785/5805 MHz - all non-DFS), `ap0` up with 192.168.43.1/24 and
tethering running. All deeper 15.1 paths work: the vendor
`android.hardware.wifi@1.0-service` creates the AP iface,
`WifiNative.getChannelsForBand(5 GHz)` returns the AP-valid frequency
list for the active country code, and `setCountryCodeHal` succeeds -
the gates that needed patching on cm-14.1 (missing HAL channel list,
country-code abort) never fire on 15.1.

**Fix:** `overlay/frameworks/base/core/res/res/values/config.xml` now
sets `config_wifi_dual_band_support=true` (the MT6632 is dual band).
The dialog then offers "5.0 GHz Band"; it still requires a known
country code (SIM present), which is correct for 5 GHz regulatory
rules.

**Why the 14.1 fixes do not carry over:** cm-14.1 had no wificond and
an MTK HAL without channel-list/country-code support, so that tree
patched netd (hostapd ctrl socket path, `interface=ap0`, rpfilter
non-fatal) and frameworks/opt/net/wifi (fixed channel 36, no
country-code abort). On 15.1 the framework writes hostapd.conf itself
(`interface=ap0`, `driver=nl80211`, via wificond's `IApInterface`)
and starts the vendor hostapd, the vendor HAL supplies the channel
list, and tethering works without the netd patches (2.4 GHz hotspot
has been in daily use). Only the resource gate was missing.

**Verification after flashing:** Settings > Network & internet >
Hotspot & tethering > Set up Wi-Fi hotspot > "Select AP Band" > "5.0
GHz Band" > Save; toggle the hotspot on and connect a client device.
`hostapd_cli -i ap0 -p /data/misc/wifi/hostapd/ctrl status` should
report `state=ENABLED` with a 5745-5805 MHz freq (ID SIM).

## 43. Hotspot 5 GHz: deterministic non-DFS channel pick (2026-12-30)

**Symptom/risk:** AOSP's `ApConfigUtil.chooseApChannel` picks a
*random* entry from the HAL's AP-valid 5 GHz frequency list on every
hotspot start. Two problems: the hotspot lands on a different channel
on every restart (observed: 5745, 5785 and 5805 MHz in successive
starts), and if the list ever contains DFS channels (52-140, 5260-5720
MHz) a pick can fail or stall behind a long CAC. The LOS 14.1 fix for
this device kept only the fixed channel 36 for exactly this reason
(14.1 tree, section 11: "only non-DFS channels are guaranteed").

**Fix:**
`patches/frameworks/opt/net/wifi/0001-nikel-5ghz-softap-deterministic-non-dfs-channel.patch`
changes `ApConfigUtil`:

- `chooseApChannel` (5 GHz): pick the first non-DFS frequency from the
  HAL list deterministically instead of a random one (new
  `isDfsFrequency` helper).
- `updateApChannelConfig`: when the HAL provides no channel list,
  keep the user's 5 GHz band with the fixed channel 36
  (`DEFAULT_AP_CHANNEL_5G`) instead of silently forcing the hotspot
  back to 2.4 GHz - the cm-14.1 behavior that made "5 GHz does
  nothing" so confusing there.

With the ID country code the MTK HAL's AP-valid list contained only
non-DFS channels in six sampled starts (5745-5805 MHz), so in practice
the deterministic pick is the first list entry (149-family); the DFS
skip is insurance for other country codes.

`SoftApManager`'s country-code abort is intentionally left alone: on
15.1 `setCountryCodeHal` succeeds (the 14.1 hunk existed only because
cm-14.1 had no wificond/vendor HAL support). With no SIM the country
code is unknown and the dialog stays 2.4-only, which is correct for
5 GHz regulatory rules.

(Postscript: the fixed channel 36 turned out to be unusable for AP
mode on this driver - see section 44, which moves the pick to the
upper non-DFS sub-band.)

## 44. Hotspot 5 GHz: channel 36 is no-IR on this driver - pick the upper sub-band (2026-12-30)

**Symptom:** with the section-43 channel pick flashed, the 5 GHz
hotspot became invisible to every client device: the toggle turned
on and the framework reported the AP enabled, but the SSID appeared
nowhere.

**Root cause (measured):** hostapd refuses the configured channel:

```
hostapd: Channel 36 (primary) not allowed for AP mode
hostapd: Configured channel (36) not found from the channel list of current mode IEEE 802.11a
hostapd: Hardware does not support configured channel
hostapd: Could not select hw_mode and channel. (-3)
hostapd: AP-DISABLED
```

The MTK driver flags 5180-5240 MHz (channels 36-48) as
no-initiating-radiation for AP mode on this unit (the country code is
never actually delivered to the driver - "CountryCode: ID was not
sent to driver" in dumpsys wifi, and cfg80211 stays on the world
domain), while 5745-5805 MHz (149-161) are accepted. The section-43
pick ("first non-DFS entry of the HAL list") therefore landed on
channel 36 - refused by hostapd, so the hotspot never beaconed. Note
that the HAL's AP-valid frequency list does include 5180, so the
framework layer cannot see the no-IR flag at all.

**Verification:** with the channel forced to 149 (apChannel=149
written to /data/misc/wifi/softap.conf - a non-zero channel passes
through the framework untouched), the AP came up for real:
`hostapd_cli status` reported `state=ENABLED freq=5745`, and a scan
from a host machine in the same room saw
`AndroidAP_6258:149:5745 MHz:94:WPA2` - beacons actually on air.

**Fix:**
`patches/frameworks/opt/net/wifi/0002-nikel-prefer-upper-non-dfs-5ghz-subband.patch`:
`chooseApChannel` (5 GHz) now prefers the first non-DFS entry
>= 5745 MHz (the upper sub-band, AP-allowed on this driver and
verified beaconing), falling back to the first non-DFS entry for
other regulatory domains. 2.4 GHz behavior is untouched.

## 45. Camera2: active CaptureModule path must trigger AF before the legacy JPEG capture (2026-12-30)

**Symptom:** even with the section-41 patch in the APK (md5-identical
to the build), rear photos in the ROM's Camera2 app still waited ~10 s
(fresh-ROM measurement: `takePicture` at 16:16:44.448, precapture
timeout at 16:16:54.455 - 10.007 s, `needAF:0 ... withAF:1 check:0`).

**Root cause (complete):** the active rear-camera path is
`CaptureModule` -> `OneCamera` v2 (`LEGACY_JPEG`) ->
`LegacyPictureTakerFactory` -> `SimpleImageCaptureCommand` -> the
framework's legacy Camera2 shim (`RequestThreadManager`). On a JPEG
capture `SimpleImageCaptureCommand` builds one
`TEMPLATE_STILL_CAPTURE` request with the JPEG stream and submits it;
there is no `CONTROL_AF_TRIGGER_START` request, so the legacy shim
calls `takePicture()` with no AF sweep in flight. The MT6631-era MTK
HAL v1 (`StreamingProcessor::preCapture`) then goes straight
`StateCameraPreview -> StatePrecapture` with `needAF:0` and waits for
an AF-done event that never comes, hitting the 10 s precapture
timeout (then running `StateAF` / the capture anyway). Continuous AF
mode does not count as a sweep here, and the old `PhotoModule` /
focus-mode-preference patches do not touch this active path.

The working third-party Camera2 legacy app shows the required
sequence: it submits two request conversions before `takePicture`
(the first maps `CONTROL_AF_TRIGGER_START` to Camera1
`Camera.autoFocus()` in `LegacyFocusStateMapper`, the second is the
JPEG request). `takePicture` then arrives while the AF sweep is in
flight: the HAL enters `StateAF`, its AF callback (`isAfCallback`)
clears the precapture gate, and the capture finishes in ~0.9 s.
Reproducing that sequence on the built-in app's request stream fixes
the active path.

**Fix:**
`patches/packages/apps/Camera2/0001-nikel-af-trigger-before-legacy-jpeg-capture.patch`
patches `SimpleImageCaptureCommand.run()`: before building and
submitting the JPEG still-capture request, it submits a non-repeating
`TEMPLATE_PREVIEW` request with
`CONTROL_AF_TRIGGER_START` (via the same metered/zoomed request
builder used for all camera requests). The legacy shim maps that
trigger to `Camera.autoFocus()`, then dispatches the JPEG request to
`takePicture()` while the sweep is in flight. `SimpleImageCaptureCommand`
is only used on `LEGACY_JPEG` devices, i.e. this phone's legacy
Camera2 shim.

**Verification after rebuilding and installing Camera2.apk:** a rear
photo should complete in ~1-2 s instead of 10 s; logcat should show
`StateCameraPreview -> StateAF` and `isAfCallback` around
`takePicture` with no `precapture timeout`, and no
`LegacyFocusStateMapper`/`LegacyRequestMapper` errors. Tap-to-focus
then shutter should also stay fast because the new trigger starts a
fresh sweep before every capture.

## 46. Hotspot 5 GHz: country-aware framework guard, fall back to 2.4 GHz (2026-12-30)

**Symptom:** after changing the hotspot password in Settings, the 5 GHz
hotspot disappeared again. Changing the password made Settings rewrite
`/data/misc/wifi/softap.conf` with `apChannel=0` (auto); the flashed
ROM still had only patch 0001, whose pick was channel 36, and hostapd
refused it again (`Channel 36 (primary) not allowed for AP mode` ->
`AP-DISABLED`). Patch 0002 already fixes the channel pick for this
driver, but it is not the whole regulatory story: this ROM never
delivers the country code to the driver (`CountryCode: ID was not sent
to driver`, world regdomain), so the vendor HAL's AP-valid frequency
list is not filtered by the user's actual country either. In a country
that does not allow 5745-5805 MHz, patch 0002 would still prefer that
band; if the HAL list did exclude it, the old fallback could pick
channel 36 (no-IR for AP on this driver) instead of a working band.

**Fix:**
`patches/frameworks/opt/net/wifi/0003-nikel-country-aware-upper-5ghz-fallback.patch`:

- `ApConfigUtil.updateApChannelConfig()` now validates the upper 5 GHz
  sub-band against the current country code using a static table
  generated from wireless-regdb 2026.05.30 (ISO alpha-2 country ->
  usable 20 MHz channels 149/153/157/161/165; a range must fit a
  channel and must not carry NO-IR or DFS; NO-OUTDOOR counts as usable
  for the indoor-hotspot case). Both automatic channel selection and
  an explicitly stored channel are checked.
- If the country code is missing/unknown, the country allows no upper
  channel, or the HAL reports no usable upper channel, the AP falls
  back to a 2.4 GHz channel instead of emitting in a forbidden band.
  It never falls back to the lower 5 GHz sub-band (channel 36 is no-IR
  for AP mode on this driver).
- `SoftApManager.startSoftAp()` checks `localConfig.apBand` (not the
  original user config) when `setCountryCodeHal()` fails, so a safe
  2.4 GHz fallback is not rejected because the saved preference still
  says 5 GHz.

**What this does and does not guarantee:** this is a framework-level
safety net for AP channel selection: in countries with no allowed upper
5 GHz channel (e.g. Japan) the hotspot comes up on 2.4 GHz instead of
the forbidden band. It does not make the MTK driver's regulatory domain
(transmit power, DFS/radar rules in station mode, country-code
propagation) correct - that would need the vendor HAL/driver to accept
and apply the country code. The static table also has to be refreshed
if wireless-regdb changes, and the Settings dialog may keep showing
the saved 5 GHz band while the running hotspot is the 2.4 GHz fallback.

**Verification:** `ApConfigUtil` compiled against minimal stubs and
passed logic checks for ID (149 only, never 165), US, JP/unknown/null
country (2.4 GHz fallback), explicit forbidden channel 165 in ID,
explicit allowed channel 149, KE (149-153 only), HAL list without an
allowed channel, HAL list unsupported, and the unchanged 2.4 GHz path.
Patch applies cleanly on top of 0001+0002 and reverses cleanly.

## 47. Hotspot: hide the 5 GHz band choice when the country does not support it (2026-12-30)

**Symptom:** after section 46, Settings still offered the 5 GHz band in
countries where the framework now refuses to use it (for example Japan,
or when the country code is missing/unknown). Picking 5 GHz then
silently came up on 2.4 GHz in the background, so the saved choice and
the running hotspot disagreed.

**Fix:** hide the 5 GHz choice when the regulatory/device check says it
is unavailable:

- `frameworks/opt/net/wifi/0004-nikel-expose-upper-5ghz-support-query.patch`:
  `ApConfigUtil.isUpper5GBandAllowed()` exposes the country table result
  and `WifiServiceImpl.is5GHzApBandSupported()` combines it with the
  `config_wifi_dual_band_support` resource.
- `frameworks/base/0001-nikel-add-5ghz-ap-band-support-query.patch`:
  adds the hidden `WifiManager.is5GHzApBandSupported()` / `IWifiManager`
  AIDL method for Settings.
- `packages/apps/Settings/0001-nikel-hide-unsupported-5ghz-hotspot-band.patch`:
  `WifiApDialog` hides the band section (`R.id.wifi_ap_band_section`)
  and forces the saved config to 2.4 GHz when unsupported;
  `WifiTetherApBandPreferenceController` hides its band preference
  instead of showing it disabled.

In a supported country (e.g. Indonesia, channel 149-161) the band
picker stays visible as before. In an unsupported country (e.g. Japan)
or with an unknown/null country code the 5 GHz option is gone and the
hotspot uses 2.4 GHz.

**Verification:** patch sequence 0001-0004 applied/reversed cleanly on
fresh `frameworks/opt/net/wifi`, `frameworks/base`, and
`packages/apps/Settings` snapshots; `ApConfigUtil.isUpper5GBandAllowed`
returned true for ID/id/US/KE and false for JP/unknown/empty/null.
Runtime verification on the phone awaits the VM build/flash.

## 48. Camera2 preview/photos much darker than OpenCamera: legacy shim defaulted to fixed [30,30] FPS (2026-12-30)

**Symptom:** in the same low-light scene with flash off, the ROM's
`com.android.camera2` rear preview and photos were much darker than
OpenCamera. EXIF of the two 3072x4096 comparison shots (both f/2.2,
metering mode 2, exposure bias 0, flash 0):

- Camera2 `IMG_20261230_221621.jpg`: exposure 0.0300 s, ISO 394,
  mean luma 9.22.
- OpenCamera `IMG_20261230_221640.jpg`: exposure 0.0600 s, ISO 1034,
  mean luma 41.96.

The preview had the same gap: screenshot crop mean luma was 12.8 at 5 s
and 9.9 at 15 s for Camera2, vs 40.9 and 42.2 for OpenCamera, so this
was not slow AE convergence.

**Root cause:** while each app's preview was active, `dumpsys
media.camera` showed only two relevant Camera1 parameter differences:

- Camera2 (framework legacy Camera2 shim): `preview-fps-range=30000,30000`,
  `metering-areas=(-1000,-1000,1000,1000,1)`.
- OpenCamera (Camera1 API directly): `preview-fps-range=5000,30000`,
  `metering-areas=(0,0,0,0,0)`.

The device's supported ranges are
`(20000,20000),(24000,24000),(5000,30000),(30000,30000)`.
`LegacyMetadataMapper.createRequestTemplate()` picked the range with
the highest upper bound, tie-breaking toward the highest lower bound,
so every request template got the fixed `[30,30]` range. On the MTK v1
HAL, a fixed 30 fps target caps AE exposure at ~30 ms; the flexible
`[5,30]` range lets the HAL drop the frame rate for the ~60 ms
exposures needed in low light (~2.3 EV more exposure times gain than
Camera2's choice).

**Isolation (on-phone, temporary Camera1 test APK, NV21 preview mean Y
after 3.5 s warm-up + 3 s measurement):**

| Case | preview-fps-range | metering/focus areas | preview | mean Y | fps |
|---|---|---|---|---|---|
| A | 30000,30000 | full (-1000..1000, w=1) | 800x600 | 45.09 | 24.15 |
| B | 5000,30000 | full (-1000..1000, w=1) | 800x600 | 130.32 | 16.65 |
| C | 30000,30000 | default/zero | 800x600 | 44.53 | 24.45 |
| D | 5000,30000 | default/zero | 800x600 | 130.20 | 16.61 |
| E | 5000,30000 | default/zero | 1440x1088 | 114.30 | 16.65 |
| F | 30000,30000 | full (-1000..1000, w=1) | 1440x1088 | 80.98 | 23.03 |

Full-frame metering areas vs default/zero made no difference (A vs C,
B vs D). The FPS range is the cause: `[5,30]` restores OpenCamera-level
brightness, and Camera2's 800x600 preview took the larger penalty with
the fixed range. This also explains the preview and the still capture
being dark: `SimpleImageCaptureCommand` uses `TEMPLATE_STILL_CAPTURE`
from the same legacy template factory.

**Fix:**
`patches/frameworks/base/0002-nikel-prefer-flexible-fps-range-for-legacy-camera2.patch`
changes the FPS tie-break in `LegacyMetadataMapper.createRequestTemplate()`:
for `TEMPLATE_PREVIEW` and `TEMPLATE_STILL_CAPTURE`, among ranges with
the highest upper bound choose the lowest lower bound (`[5000,30000]`
here); `TEMPLATE_RECORD` keeps the higher lower bound (`[30000,30000]`)
so video recording does not drop frames in low light.
`LegacyRequestMapper.convertAeFpsRangeToLegacy()` already maps
`[5000,30000]` back to the exact supported Camera1 range, so no warning
is logged. Applied cleanly on top of `frameworks/base` patch 0001.

**Verification:** the patch series applies cleanly to a fresh
`frameworks/base` snapshot; the on-phone Camera1 isolation test shows
the `[5,30]` brightness fix. Runtime verification of Camera2 itself
awaits a ROM rebuild (framework) with the Camera2 AF-trigger patch
(section 45) and a flash: in the same low-light scene Camera2 preview
and photos should match OpenCamera brightness (EXIF exposure near
60 ms instead of pinned at 30 ms).

## 49. Camera2 HDR capture hangs: MTK HAL sends proprietary callbacks, not Camera1 JPEG (2026-12-30)

**Symptom:** with HDR ON in the ROM's `com.android.camera2`, tapping
the shutter left the UI stuck on the progress overlay with the shutter
disabled and no file saved. The app logged `Hit timeout for jpeg
callback!` and `Capture failed for request` about 4 s after the
shutter. HDR OFF (`scene-mode=auto`) captured normally in ~0.3-0.9 s.

**Root cause:** the HDR HAL path runs, but never delivers a standard
Camera1 JPEG callback:

- With HDR ON, `dumpsys media.camera` showed
  `scene-mode: hdr`, `preview-size: 800x600`, `picture-size: 4096x3072`,
  `preview-fps-range: 30000,30000`. The MTK v1 HAL logged
  `updateShotMode <shot mode> 0x12(ZSD HDR)`, then ran `HDRNode`,
  `HDR_CUST SWHDR FrmNum = 2` (frames at ~30 ms/gain 2560 and
  ~60 ms/gain 10320), `HdrCore`/`AppHdr` fusion, and `JpgEncHal
  result:0, size:1298860` followed by `mtkcam/exif`. No
  `Received jpeg.` ever reached the legacy Camera2 shim; it timed out
  at `JPEG_FRAME_TIMEOUT = 4000` and failed the request.
- With HDR OFF, the HAL logged `updateShotMode 0x8(ZSD)`, encoded the
  JPEG, and the shim logged `Received jpeg.` / `Producing jpeg buffer...`
  and saved the photo.
- A temporary direct Camera1 test app isolated the HAL from the Camera2
  shim. `scene-mode=auto` delivered `onShutter` at ~28 ms and
  `onPictureTaken` in 222 ms (fixed `[30,30]`, 800x600 preview) and
  592 ms (flexible `[5,30]`, 1920x1088 preview). `scene-mode=hdr`
  produced no `onShutter` and no `onPictureTaken` in either
  configuration, even though the HAL completed ZSD HDR fusion and
  JPEG encoding (`JpgEncHal result:0, size:2138128` in ~0.5 s for the
  flexible test).
- Enabling `dumpsys media.camera -v 2` showed the exact callback
  problem during the HDR capture:
  `notifyCallback(1073741824)` (0x40000000),
  `dataCallback(536870912)` (0x20000000), and
  `notifyCallback(1073741824)`. `CameraClient` dropped all of them with
  `lockIfMessageWanted(...): dropped unwanted message`, because a
  Camera1 client only enables the standard `CAMERA_MSG_*` bits.
  `notifyCallback(2)` (`CAMERA_MSG_SHUTTER`) and
  `dataCallback(256)` (`CAMERA_MSG_COMPRESSED_IMAGE`) were never sent.
  The 4 s legacy-shim timeout is therefore only the visible symptom;
  increasing it would not produce a photo.

OpenCamera's HDR works because it does not use the HAL HDR scene mode:
its APK dex shows `PhotoMode.HDR` with `HDRProcessor` /
`JavaImageFunctionsHDR` and `BURSTTYPE_EXPO` exposure bracketing
(`takePictureBurstBracketing`, `want_expo_bracketing`), i.e. software
bracketing and merge/tone-mapping on top of normal captures.

**Fix:** hide and disable the broken HDR scene-mode option in the
built-in Camera2 app on nikel:

- `patches/packages/apps/Camera2/0002-nikel-disable-broken-hdr-scene-mode.patch`:
  `CaptureModule.getHardwareSpec().isHdrSupported()` returns false for
  `Build.DEVICE == "nikel"`. This hides the HDR toggle/indicator and
  makes `OneCameraCaptureSetting` force the HDR scene setting to false,
  so normal captures keep working even if the stored HDR preference was
  on. `CameraAppUI.onChangeCamera()` overwrites the saved
  `KEY_HDR_SUPPORT_MODE_BACK_CAMERA` with `none` so an existing install
  with a stale `hdr` support value hides the option instead of showing
  a disabled button.

Software HDR remains available through OpenCamera; the built-in
Camera2 app now stays on the normal capture path.

**Verification:** patch 0002 applies and reverses cleanly on top of
Camera2 patch 0001 on a fresh snapshot; the on-phone Camera1 diagnostic
proved the missing standard callback. The built-in Camera2 UI change
awaits the next ROM build/flash. The temporary diagnostic APK was
uninstalled after testing and `/system` was left unchanged.

## 50. Camera2 rear video recording fails in default UHD 4K mode (2026-12-31)

**Symptom:** in the ROM's built-in `com.android.camera2`, rear video
recording with the default quality ("UHD 4K") never saved a file: the
recording UI started, then the recorder failed with no video output.
Front video and all still photos worked. Switching Back camera video to
"HD 1080p" made rear recording work: `VID_20261231_080758.mp4` was
1920x1080 H.264, 144 frames over 4.9 s (~29.4 fps), with AAC audio.

**Root cause:** the default back video quality is `large`
(`Keys.KEY_VIDEO_QUALITY_BACK` gets `pref_video_quality_large`), and
`SettingsUtil.getSelectedVideoQualities()` maps `large` to the first
supported entry of `sVideoQualities`, which starts with
`CamcorderProfile.QUALITY_2160P`. On nikel, `CamcorderProfile.hasProfile(0,
QUALITY_2160P)` returns true because the MTK v1 HAL advertises 3840x2160
in its video-size list, so the app picks 4K. The HAL/encoder combination
cannot actually record 4K; during the 4K attempt (logcat):

- `MPEG4Writer` configured a 43 Mbps 3840x2160 track;
- `CameraSource: Failed to set video encoder format/dataspace ... due to
  -74`;
- the HAL logged `StreamingProcessor` stop / `Pmgr` error while starting
  the recording path;
- `MediaRecorder error. what=268435556. extra=-1007`, then
  `CAM_VideoModule: stop fail`, and `MPEG4Writer` wrote zero recorded
  samples (`The number of recorded samples is 0`); no file was saved.

1080p rear recording works and was bright in normal room light (mean RGB
~107.7, 103.5, 96.8), so the failure is specific to the unsupported 4K
profile, not rear video in general.

**Fix:**
`patches/packages/apps/Camera2/0003-nikel-cap-video-quality-at-1080p.patch`
makes `SettingsUtil.isVideoQualitySupported()` return false for
`QUALITY_2160P` when `Build.DEVICE` is `nikel`. As a result the largest
supported profile is 1080p, the default `large` setting selects 1080p,
and "UHD 4K" is no longer listed in the Back camera video quality
dialog. Existing installs that still have `large` saved automatically
resolve to 1080p; no framework or vendor HAL change is needed.

**Verification:** patch 0003 applies and reverses cleanly on a fresh
Camera2 snapshot stacked after patches 0001 and 0002. Runtime
verification on the phone
awaits the next ROM build/flash: default rear video quality should be
HD 1080p with UHD 4K absent from the dialog, and a rear 1080p recording
should save with audio.

## 51. Camera2 rear video still dark in low light: VideoModule pinned fixed [30,30] FPS (2026-12-31)

**Symptom:** after section 48 fixed Camera2 preview and still photos in
low light, low-light rear video in the built-in Camera2 app was still
dark. Front video played smoothly, and still photos matched OpenCamera
brightness.

**Root cause:** the built-in Camera2 app's video mode is `VideoModule`,
which uses the Camera1 API directly (`android.hardware.Camera` through
`frameworks/ex/camera2/portability`), not the framework legacy Camera2
shim changed in section 48. In `VideoModule.setCameraParameters()` it
selects the FPS range with
`CameraUtil.getMaxPreviewFpsRange(mCameraCapabilities.getSupportedPreviewFpsRange())`.
The portability capability list sorts the HAL's ranges as
`(20000,20000),(24000,24000),(5000,30000),(30000,30000)`, so the last
element is the fixed `[30000,30000]` range; `dumpsys media.camera`
during Camera2 video mode showed `preview-fps-range: 30000,30000` for
the video client. The MTK v1 HAL caps AE exposure at ~30 ms with a
fixed 30 fps target (section 48's on-phone Camera1 isolation measured
preview mean Y 45 at `[30,30]` vs 130 at `[5,30]`), so low-light video
remained underexposed even though still photos now use the flexible
range.

**Fix:**
`patches/packages/apps/Camera2/0004-nikel-use-flexible-fps-range-for-video.patch`
makes `VideoModule.setCameraParameters()` on nikel use
`CameraUtil.getPhotoPreviewFpsRange()` (lowest supported min with a
30 fps ceiling, i.e. `[5000,30000]` here) instead of
`getMaxPreviewFpsRange()`, and handles a null result before falling
back to `mProfile.videoFrameRate`. In bright scenes AE still runs at
30 fps; in low light it can lower the frame rate to lengthen exposure
(up to ~200 ms at 5 fps) so the recorded video is bright instead of
stuck at 1/30 s.

**Verification:** patch 0004 applies and reverses cleanly on a fresh
Camera2 snapshot stacked after patches 0001-0003. Runtime verification
on the phone awaits the next ROM build/flash: rear video in the same
low-light scene as section 48 should be bright, rear 1080p recording
should still save with audio, and normal-light video should stay near
30 fps. Front video remains on the same VideoModule path and is
expected to behave identically.
