/*
 * nikel consumer IR HAL (consumerir.mt6797) — built from source since
 * 2026-12-29, replacing the MIUI blob (proprietary-files-nikel.txt).
 *
 * WHY A NEW ENCODING
 *
 * The kernel driver behind /dev/irtx is the RELEASED MediaTek mt_irtx
 * driver (identical in SHIFTPHONES' tree and Xiaomi's released nikel
 * source). It does NOT parse what it is given: it streams the write()
 * buffer raw as a 1-bit-per-microsecond baseband (PWM memory mode,
 * HDURATION = LDURATION = 25 at 26 MHz) and expects the 38 kHz carrier to
 * already be IN that bitstream. The stock bd54 kernel that MIUI/LOS 14.1
 * shipped contains an UNRELEASED later version with a duration parser on
 * top ("zly" code), which is why the MIUI Oreo-era blob — and LOS 14.1's
 * fixed HAL — send mark/space DURATIONS one u32 each: those pair with
 * bd54, and only with bd54. Feeding that format to the released driver
 * makes it emit garbage modulation: IR dead on every app.
 *
 * This HAL expands the app's mark/space pattern (element 0 is a MARK) into
 * the baseband the released driver actually streams:
 *
 *      bit i (LSB-first, one bit per microsecond):
 *          1 when inside a mark AND the carrier square wave is on,
 *          0 otherwise
 *
 * with the square wave synthesised inside marks at the requested carrier
 * frequency (h = round(1e6 / (2f)) us on, h us off). Verified
 * end-to-end against a Daikin AC on 2026-12-29: power ON and power OFF
 * both reproduce from the stock remote app, through the full stack
 * (app -> ConsumerIrService -> ir@1.0 HIDL -> this HAL -> /dev/irtx).
 *
 * Two further fixes over the MIUI blob, both required by Lineage's
 * android.hardware.ir@1.0-impl:
 *      - transmit() returns 0 on success (the impl treats any non-zero as
 *        failure; the blob returned the byte count, so every successful
 *        transmit was logged as "Error transmitting: -1").
 *      - the struct layout is the Xiaomi consumerir_device_t ABI (see
 *        include/hardware/consumerir.h) — the upstream layout crashes the
 *        HAL service and, through it, system_server.
 *
 * The full investigation is in device_xiaomi_nikel/BUGFIXES.md section 33.
 */

#define LOG_TAG "ConsumerIrHal"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/ioctl.h>

#include <cutils/log.h>
#include <cutils/properties.h>

#include <hardware/hardware.h>
#include <hardware/consumerir.h>

#define ARRAY_SIZE(a) (sizeof(a) / sizeof(a[0]))

/*
 * The carrier the driver synthesises its own timing from is set by ioctl
 * (IRTX_IOC_SET_CARRIER_FREQ); we synthesise the same carrier in the
 * baseband. _IOW('R', 0, unsigned int).
 */
#define IRTX_IOC_SET_CARRIER_FREQ _IOW('R', 0, unsigned int)

#define IRTX_DEVICE "/dev/irtx"

/* framework MAX_XMIT_TIME (ConsumerIrService) — also our memory guard:
 * 2,000,000 us -> 62,500 u32 wave words -> 250 KB. */
#define MAX_TOTAL_US 2000000

#define PROP_LOG_ENABLE "irtx.hal.log.enable"
#define PROP_LOG_ENABLE_VAL "1"

static const consumerir_freq_range_t consumerir_freqs[] = {
    {.min = 30000, .max = 30000},
    {.min = 33000, .max = 33000},
    {.min = 36000, .max = 36000},
    {.min = 38000, .max = 38000},
    {.min = 40000, .max = 40000},
    {.min = 56000, .max = 56000},
};

static int log_enabled(void)
{
    char value[PROPERTY_VALUE_MAX] = {'\0'};
    int ret = property_get(PROP_LOG_ENABLE, value, NULL);

    if (ret > 0)
        return !strcmp(value, PROP_LOG_ENABLE_VAL);
    return 0;
}

/*
 * Expand the pattern into wave_buffer (caller-checked for total length):
 * one u32 per 32 baseband bits, LSB-first, bit set = carrier on.
 * Returns the number of u32 words written.
 */
static int consumerir_expand(const int pattern[], int pattern_len,
                             int carrier_freq, unsigned int *wave_buffer)
{
    long i, j;
    int level = 1;          /* element 0 is a MARK */
    unsigned int bit_ptr = 0, int_ptr = 0;
    int half = (1000000 + carrier_freq) / (2 * carrier_freq);

    if (half < 1)
        half = 1;

    for (i = 0; i < pattern_len; i++) {
        for (j = 0; j < pattern[i]; j++) {
            if (level && ((j % (2 * half)) < half))
                wave_buffer[int_ptr] |= (1u << bit_ptr);
            bit_ptr++;
            if (bit_ptr == 32) {
                bit_ptr = 0;
                int_ptr++;
            }
        }
        level = !level;
    }
    return (int)int_ptr + (bit_ptr ? 1 : 0);
}

static int consumerir_transmit(struct consumerir_device *dev,
    int carrier_freq, const int pattern[], int pattern_len)
{
    (void)dev;
    long i;
    int total_time = 0;    /* microseconds */
    int fd, buffer_len, words;
    int ret = -1;
    unsigned int *wave_buffer = NULL;

    if (pattern_len <= 0 || pattern == NULL || carrier_freq <= 0)
        return -1;

    for (i = 0; i < pattern_len; i++) {
        if (pattern[i] < 0)
            return -1;
        total_time += pattern[i];
    }
    if (total_time <= 0 || total_time > MAX_TOTAL_US)
        return -1;

    ALOGD("transmit for %d uS at %d Hz\n", total_time, carrier_freq);
    ALOGD("pattern_len:%d, pattern[]:\n", pattern_len);

    if (log_enabled()) {
        for (i = 0; i < pattern_len; i++)
            ALOGD("0x%x, ", pattern[i]);
        ALOGD("\n");
    }

    buffer_len = (total_time + 31) / 32;
    wave_buffer = calloc(buffer_len, 4);
    if (!wave_buffer) {
        ALOGE("malloc(%d) fail\n", buffer_len * 4);
        return -1;
    }

    words = consumerir_expand(pattern, pattern_len, carrier_freq, wave_buffer);
    if (words != buffer_len) {
        ALOGE("expand mismatch: %d words for %d us\n", words, total_time);
        goto exit;
    }

    fd = open(IRTX_DEVICE, O_RDWR);
    if (fd < 0) {
        ALOGE("file open fail, errno=%d\n", errno);
        goto exit;
    }

    ret = ioctl(fd, IRTX_IOC_SET_CARRIER_FREQ, &carrier_freq);
    if (ret) {
        ALOGE("file ioctl(0x%x) fail, errno=%d\n",
              (unsigned int)IRTX_IOC_SET_CARRIER_FREQ, errno);
        ret = -1;
        goto exit_close;
    }

    ALOGD("wave: %d u32 (1 bit per us, carrier %d Hz, half-period %d us)\n",
          buffer_len, carrier_freq, (1000000 + carrier_freq) / (2 * carrier_freq));

    if (log_enabled()) {
        int n = buffer_len < 8 ? buffer_len : 8;
        for (i = 0; i < n; i++)
            ALOGD("&wave_buffer[%d]: 0x%x\n", (int)i, wave_buffer[i]);
    }

    ret = write(fd, (char *)wave_buffer, buffer_len * 4);

    /* The driver returns the full byte count on success and 0 (not a
     * negative errno) when it cannot emit the buffer. Only the exact
     * count is success. */
    if (ret != buffer_len * 4) {
        ALOGE("file write short: ret=%d expected=%d errno=%d\n",
              ret, buffer_len * 4, errno);
        ret = -1;
        goto exit_close;
    }

    ALOGD("data is delivered to kernel, sleep now\n");
    ret = 0;

exit_close:
    close(fd);
exit:
    free(wave_buffer);
    return ret;
}

static int consumerir_get_num_carrier_freqs(struct consumerir_device *dev)
{
    (void)dev;
    return ARRAY_SIZE(consumerir_freqs);
}

static int consumerir_get_carrier_freqs(struct consumerir_device *dev,
    size_t len, consumerir_freq_range_t *ranges)
{
    (void)dev;
    size_t to_copy = ARRAY_SIZE(consumerir_freqs);

    to_copy = len < to_copy ? len : to_copy;
    memcpy(ranges, consumerir_freqs, to_copy * sizeof(consumerir_freq_range_t));
    return to_copy;
}

static int consumerir_close(struct hw_device_t *dev)
{
    if (dev)
        free(dev);
    return 0;
}

static int consumerir_open(const struct hw_module_t *module, const char *name,
        struct hw_device_t **device)
{
    consumerir_device_t *dev;

    if (strcmp(name, CONSUMERIR_TRANSMITTER) != 0)
        return -EINVAL;
    if (device == NULL) {
        ALOGE("NULL device on open");
        return -EINVAL;
    }

    /* calloc: the Xiaomi layout's extension and reserved slots must be
     * NULL, exactly like the MIUI blob leaves them. */
    dev = calloc(1, sizeof(*dev));
    if (!dev)
        return -ENOMEM;

    dev->common.tag = HARDWARE_DEVICE_TAG;
    dev->common.version = 0;
    dev->common.module = (struct hw_module_t *)module;
    /* common.close (the standard hw_device_t field at 0x18) stays NULL:
     * the impl calls the Xiaomi-layout close at 0x70 instead. */
    dev->close = consumerir_close;
    dev->transmit = consumerir_transmit;
    dev->get_num_carrier_freqs = consumerir_get_num_carrier_freqs;
    dev->get_carrier_freqs = consumerir_get_carrier_freqs;

    *device = &dev->common;
    return 0;
}

static struct hw_module_methods_t consumerir_module_methods = {
    .open = consumerir_open,
};

consumerir_module_t HAL_MODULE_INFO_SYM = {
    .common = {
        .tag                = HARDWARE_MODULE_TAG,
        .module_api_version = CONSUMERIR_MODULE_API_VERSION_1_0,
        .hal_api_version    = HARDWARE_HAL_API_VERSION,
        .id                 = CONSUMERIR_HARDWARE_MODULE_ID,
        .name               = "nikel consumer IR HAL (carrier-in-baseband)",
        .author             = "LineageOS 15.1 nikel port",
        .methods            = &consumerir_module_methods,
    },
};
