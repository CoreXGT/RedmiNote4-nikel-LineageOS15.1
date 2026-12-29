/*
 * Copyright (C) 2013 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#ifndef ANDROID_INCLUDE_HARDWARE_CONSUMERIR_NIKEL_H
#define ANDROID_INCLUDE_HARDWARE_CONSUMERIR_NIKEL_H

#include <stdint.h>
#include <sys/cdefs.h>
#include <hardware/hardware.h>

__BEGIN_DECLS

#define CONSUMERIR_MODULE_API_VERSION_1_0 HARDWARE_MODULE_API_VERSION(1, 0)

#define CONSUMERIR_HARDWARE_MODULE_ID "consumerir"
#define CONSUMERIR_TRANSMITTER "transmitter"

typedef struct consumerir_freq_range {
    int min;
    int max;
} consumerir_freq_range_t;

/*
 * nikel: the ROM's android.hardware.ir@1.0-impl (Lineage's
 * hardware/interfaces ir/1.0/default passthrough wrapper) was built against
 * the XIAOMI consumerir.h layout, not the upstream one. Both were recovered
 * from binaries actually shipped on this ROM (the MIUI consumerir.mt6797.so
 * blob's open() stores, and the impl's own call sites):
 *
 *      close                  @ struct + 0x70
 *      transmit               @ struct + 0x78
 *      get_num_carrier_freqs  @ struct + 0x80
 *      get_carrier_freqs      @ struct + 0x88
 *
 * with ten extension pointer slots between hw_device_t and close, the
 * standard hw_device_t close field at 0x18 left NULL, and the struct 0xb8
 * bytes in total. The upstream layout (transmit at 0x20) is
 * ABI-inCOMPATIBLE with the impl binary: an HAL built against it makes the
 * impl call a NULL pointer and kills ir@1.0-service — and every later IR
 * use then aborts system_server through libhidl's assertOk() on the dead
 * proxy (see BUGFIXES.md section 33).
 *
 * This header is compiled against INSTEAD of the tree's
 * hardware/libhardware/include/hardware/consumerir.h: Android.mk puts this
 * directory first on LOCAL_C_INCLUDES.
 */
typedef struct consumerir_device {
    struct hw_device_t common;
    void *xiaomi_ext[10];
    int (*close)(struct hw_device_t *device);
    int (*transmit)(struct consumerir_device *dev, int carrier_freq,
            const int pattern[], int pattern_len);
    int (*get_num_carrier_freqs)(struct consumerir_device *dev);
    int (*get_carrier_freqs)(struct consumerir_device *dev,
            size_t len, consumerir_freq_range_t *ranges);
    void *reserved2[5];
} consumerir_device_t;

typedef struct consumerir_module {
    struct hw_module_t common;
} consumerir_module_t;

__END_DECLS

#endif  /* ANDROID_INCLUDE_HARDWARE_CONSUMERIR_NIKEL_H */
