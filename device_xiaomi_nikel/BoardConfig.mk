#
# Copyright (C) 2026 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#
# Redmi Note 4 (MTK, "nikel") - LineageOS 15.1, non-Treble, bring-up build.
# SoC userspace: SHIFT5me ShiftOS 8.1 vendor blobs. Kernel: SHIFT's MT6797
# Oreo kernel + nikel board drivers (built separately, used as a prebuilt).

DEVICE_PATH := device/xiaomi/nikel

# Architecture (MT6797 / Helio X20: 2x A72 + 8x A53)
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-a
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := cortex-a53

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv7-a-neon
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := cortex-a53

TARGET_BOARD_PLATFORM := mt6797
TARGET_BOOTLOADER_BOARD_NAME := mt6797
TARGET_NO_BOOTLOADER := true
BOARD_HAS_MTK_HARDWARE := true
MTK_HARDWARE := true

# Kernel: prebuilt Image.gz-dtb from our kernel build (nikel_setup_and_build.sh).
# Copy nikel-Image.gz-dtb to prebuilt/Image.gz-dtb before building.
TARGET_PREBUILT_KERNEL := $(DEVICE_PATH)/prebuilt/Image.gz-dtb
BOARD_KERNEL_IMAGE_NAME := Image.gz-dtb

# boot.img header values as on nikel (identical to the TWRP image that boots
# our kernel): kernel 0x40080000, ramdisk 0x45000000, tags 0x44000000
BOARD_KERNEL_BASE := 0x40000000
BOARD_KERNEL_PAGESIZE := 2048
BOARD_KERNEL_OFFSET := 0x00080000
BOARD_RAMDISK_OFFSET := 0x05000000
BOARD_KERNEL_TAGS_OFFSET := 0x04000000
BOARD_MKBOOTIMG_ARGS := \
    --kernel_offset $(BOARD_KERNEL_OFFSET) \
    --ramdisk_offset $(BOARD_RAMDISK_OFFSET) \
    --tags_offset $(BOARD_KERNEL_TAGS_OFFSET)

BOARD_KERNEL_CMDLINE := bootopt=64S3,32N2,64N2
# Bring-up: SELinux permissive (the vendor services have no nikel policy
# yet). Must stay the FIRST argument after bootopt: nikel's LK keeps only
# ~100 characters of the command line, and when androidboot.opt_sim_count
# pushed this flag past the cut (20261229 build) the ROM bootlooped at the
# MI logo - init then defaulted to enforcing and denied every unlabeled
# vendor binary (BUGFIXES section 37).
BOARD_KERNEL_CMDLINE += androidboot.selinux=permissive
# LTE: the MTK RIL gates LTE on the ro.boot.opt_lte_support property
# (librilutilsmtk isLteSupport() == atoi(property_get("ro.boot.opt_lte_support"))).
# nikel's LK does not set it, so isLteSupport() returns 0 and the RIL only ever
# sends AT+ERAT=2,0 (2G-only) -> the modem is stuck on GSM/EDGE. Passing
# androidboot.opt_lte_support=1 here makes isLteSupport() return 1. It must stay
# an androidboot.* arg (the LK only forwards those) and within the LK's ~100
# character command line budget. androidboot.hardware is
# intentionally not repeated here: the LK already appends it.
BOARD_KERNEL_CMDLINE += androidboot.opt_lte_support=1

# MTK RIL getMdMaxSimCount()/getSimCount() reads ro.boot.opt_sim_count, but
# the LK's ~100 character command line budget has no room for a third
# androidboot.* argument (see above), so the real slot count (issue #4
# investigation, hygiene) is set in init.nikel.rc together with the other
# ro.boot.opt_* modem options.

# Partitions (bytes) - measured on nikel: /proc/partitions, 16 GB unit.
# userdata differs on 32/64 GB units; it is only used for userdata.img, which
# is never flashed.
BOARD_FLASH_BLOCK_SIZE := 131072
BOARD_BOOTIMAGE_PARTITION_SIZE := 16777216
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 16777216
BOARD_SYSTEMIMAGE_PARTITION_SIZE := 3221225472
BOARD_CACHEIMAGE_PARTITION_SIZE := 452984832
BOARD_USERDATAIMAGE_PARTITION_SIZE := 11118033920
BOARD_CACHEIMAGE_FILE_SYSTEM_TYPE := ext4
TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true

# No vendor partition: vendor lives in /system/vendor
TARGET_COPY_OUT_VENDOR := system/vendor

# Display (5.5" 1080x1920)
TARGET_SCREEN_HEIGHT := 1920
TARGET_SCREEN_WIDTH := 1080
USE_OPENGL_RENDERER := true
NUM_FRAMEBUFFER_SURFACE_BUFFERS := 3
# SHIFT's hwcomposer.mt6797.so is a HWC2 module: SurfaceFlinger must use
# the HWC2 path (through the composer@2.1 service), or it calls HWC1 hooks
# that do not exist and crashes in queryDisplayProperties().
TARGET_USES_HWC2 := true

# Wi-Fi: wifi HAL service, libwifi-hal, wpa_supplicant and hostapd all come prebuilt
# from SHIFT's vendor. BOARD_WLAN_DEVICE stays unset: "MediaTek" would make the
# build compile libwifi-hal-mt66xx, whose source is not in Lineage.
WIFI_DRIVER_FW_PATH_PARAM := "/dev/wmtWifi"
WIFI_DRIVER_FW_PATH_STA := STA
WIFI_DRIVER_FW_PATH_AP := AP
WIFI_DRIVER_FW_PATH_P2P := P2P
WIFI_HIDL_FEATURE_DISABLE_AP_MAC_RANDOMIZATION := true

# Bluetooth (HAL prebuilt from SHIFT's vendor: android.hardware.bluetooth@1.0-service-mediatek)
BOARD_HAVE_BLUETOOTH := true
BOARD_HAVE_BLUETOOTH_MTK := true
BOARD_BLUETOOTH_BDROID_BUILDCFG_INCLUDE_DIR := $(DEVICE_PATH)/bluetooth

# HIDL: SHIFT's vendor manifest minus the HALs this build does not start
DEVICE_MANIFEST_FILE := $(DEVICE_PATH)/manifest.xml

# Recovery (Lineage recovery; TWRP stays installed separately)
TARGET_RECOVERY_FSTAB := $(DEVICE_PATH)/rootdir/fstab.mt6797
TARGET_RECOVERY_PIXEL_FORMAT := "RGBA_8888"
# Do not build recovery.img. The ROM zip never writes the recovery partition
# (the updater-script flashes system, boot and the logo only; TWRP stays on
# the partition - see releasetools.py), so the image is a build-graph
# artifact nobody uses. It was already at 17021568 bytes, 9.6 KB under its
# 17031168-byte budget (16 MiB partition, x33/32 headroom, 270336 reserve)
# with the 20261226 kernel; the Goodix GT915L second-source driver
# (+102 KB, kernel patch 0025, required for this unit's touch) and the FM
# kernel built on top of it pushed it to 17123328, and "recovery.img too
# large" broke the ROM build (BUGFIXES section 40). Remove this line to
# build a Lineage recovery again; it then has to be slimmed by ~1 MB to
# fit (its ramdisk ships unstripped binaries: adbd 1.7 MB, minivold
# 1.7 MB, sbin/recovery 3.8 MB).
TARGET_NO_RECOVERY := true

# SELinux: empty device policy for now (permissive bring-up)
BOARD_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy

# Misc
TARGET_EXFAT_DRIVER := sdfat
BLOCK_BASED_OTA := false

# SoC / telephony properties for SHIFT's blobs (see system.prop)
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/system.prop

# Proprietary blobs
-include vendor/xiaomi/nikel/BoardConfigVendor.mk

# Boot animation: nikel's own story animation (bootanimation/bootanim.py renders it)
TARGET_BOOTANIMATION := $(DEVICE_PATH)/bootanimation/bootanimation.zip

# ROM zip also flashes the boot logo (releasetools.py, radio/logo.bin)
TARGET_RELEASETOOLS_EXTENSIONS := $(DEVICE_PATH)
