# nikel consumer IR HAL — built from source since 2026-12-29.
#
# Replaces the two MIUI consumerir.mt6797.so blobs (removed from
# proprietary-files-nikel.txt). The encoding, ABI and history are
# documented in device_xiaomi_nikel/BUGFIXES.md section 33.
#
# The include/ directory MUST come before the tree's libhardware: the
# ROM's android.hardware.ir@1.0-impl calls through the XIAOMI
# consumerir_device_t layout (close@0x70/transmit@0x78/
# get_num_carrier_freqs@0x80/get_carrier_freqs@0x88); building against the
# upstream layout crashes the HAL service and, through it, system_server.
# See include/hardware/consumerir.h.

LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)

LOCAL_C_INCLUDES := $(LOCAL_PATH)/include \
    $(TOPDIR)/hardware/libhardware_legacy/include \
    $(TOPDIR)/hardware/libhardware/include

LOCAL_MODULE := consumerir.mt6797
LOCAL_MODULE_RELATIVE_PATH := hw
LOCAL_SRC_FILES := consumerir.c
LOCAL_SHARED_LIBRARIES := liblog libcutils
LOCAL_MODULE_TAGS := optional

# nikel is an arm64 target: the ir@1.0-service runs 64-bit, so the 64-bit
# variant is the one actually loaded; keep the 32-bit variant as well for
# any 32-bit client (mirrors the 14.1 device tree's module).
LOCAL_MULTILIB := both

include $(BUILD_SHARED_LIBRARY)
