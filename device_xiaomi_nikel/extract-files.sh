#!/bin/bash
#
# Copyright (C) 2026 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#
# Builds vendor/xiaomi/nikel from two sources:
#   1) SHIFT's vendor image, unpacked (e.g. ~/nikel/shift-vendor)  -> proprietary-files.txt
#   2) nikel stock MIUI /system copy (e.g. .../stock-3x64)          -> proprietary-files-nikel.txt
#
# Usage:  ./extract-files.sh <unpacked-shift-vendor-dir> <stock-3x64-dir>
#

set -e

DEVICE=nikel
VENDOR=xiaomi

MY_DIR="${BASH_SOURCE%/*}"
if [[ ! -d "$MY_DIR" ]]; then MY_DIR="$PWD"; fi
MY_DIR="$(cd "$MY_DIR" && pwd)"

LINEAGE_ROOT="$MY_DIR"/../../..
HELPER="$LINEAGE_ROOT"/vendor/lineage/build/tools/extract_utils.sh
if [ ! -f "$HELPER" ]; then
    echo "Unable to find helper script at $HELPER"
    exit 1
fi
. "$HELPER"

if [ $# -ne 2 ] || [ ! -f "$1/build.prop" ] || [ ! -d "$2/system" ]; then
    echo "Usage: $0 <unpacked-shift-vendor-dir> <stock-3x64-dir>"
    echo "  first:  folder with SHIFT's vendor files (has build.prop, lib/, bin/ ...)"
    echo "  second: folder that contains system/ copied from the MIUI phone"
    exit 1
fi
SHIFT_VENDOR="$(cd "$1" && pwd)"
NIKEL_STOCK="$(cd "$2" && pwd)"

# extract_utils looks files up relative to /system, with or without a
# leading "system/" depending on the entry - provide both layouts via links.
LINKS="$(mktemp -d)"
trap 'rm -r "$LINKS"' EXIT
mkdir -p "$LINKS/shift/system" "$LINKS/nikel"
ln -s "$SHIFT_VENDOR" "$LINKS/shift/vendor"
ln -s "$SHIFT_VENDOR" "$LINKS/shift/system/vendor"
ln -s "$NIKEL_STOCK/system" "$LINKS/nikel/system"
for d in app bin etc lib lib64 vendor; do
    [ -e "$NIKEL_STOCK/system/$d" ] && ln -s "$NIKEL_STOCK/system/$d" "$LINKS/nikel/$d"
done

# Fresh vendor/xiaomi/nikel, then both extractions into it
setup_vendor "$DEVICE" "$VENDOR" "$LINEAGE_ROOT" false true

echo "== SHIFT5me ShiftOS 8.1 vendor (SoC)"
extract "$MY_DIR"/proprietary-files.txt "$LINKS/shift"
echo "== nikel stock MIUI (Trustonic)"
extract "$MY_DIR"/proprietary-files-nikel.txt "$LINKS/nikel"

echo "== nikel fix-ups"
python3 "$MY_DIR"/camera/patch_libcameracustom.py "$LINEAGE_ROOT"/vendor/"$VENDOR"/"$DEVICE"/proprietary

# /dev/fm: FMRadio runs as uid system and cannot open the stock 0660
# media:media node, and ueventd re-applies its rule after init's chmod -
# fix the mode at the source instead (BUGFIXES section 38).
FM_UEVENTD="$LINEAGE_ROOT"/vendor/"$VENDOR"/"$DEVICE"/proprietary/vendor/ueventd.rc
python3 - "$FM_UEVENTD" <<'EOF'
import re, sys
p = sys.argv[1]
s = open(p).read()
new, n = re.subn(r'(?m)^(/dev/fm\s+)0660(\s+media\s+media)', r'\g<1>0666\g<2>', s)
if n != 1:
    print("ueventd /dev/fm rule: UNEXPECTED (%d matches) - vendor file changed?" % n)
    sys.exit(1)
open(p, 'w').write(new)
print("ueventd /dev/fm rule: 0660 -> 0666 (applied)")
EOF

# FM scan/seek thresholds: the SHIFT vendor fm_cust.cfg accepts every
# 1.7 MHz spur and sideband leak (RSSI -270..-287) while rejecting real
# stations (SMG 16421, ATDC 3496, sync check). These tuned thresholds keep
# the audible stations, including 106.2 MHz, and drop the spur crowd;
# the app's own audio verification then prunes the rest (BUGFIXES 39).
FM_CFG="$LINEAGE_ROOT/vendor/$VENDOR/$DEVICE/proprietary/vendor/firmware/fm_cust.cfg"
python3 - "$FM_CFG" <<'EOF'
import re, sys
p = sys.argv[1]
s = open(p).read()

def replace_value(text, key, value):
    return re.subn(r'(?m)^(%s\s*=\s*)-?\d+(\s*)$' % key,
                   r'\g<1>%s\g<2>' % value, text)

for key, value in (("FM_RX_RSSI_TH_LONG", -269),
                   ("FM_RX_RSSI_TH_SHORT", -269),
                   ("FM_RX_SMG_TH", 3000)):
    s, n = replace_value(s, key, value)
    if n != 1:
        print("fm_cust.cfg %s: UNEXPECTED (%d matches) - vendor file changed?"
              % (key, n))
        sys.exit(1)

s, n = replace_value(s, "FM_RX_ATDC_TH", 6500)
if n == 0:
    s, n = re.subn(r'(?m)^(FM_RX_SMG_TH\s*=\s*3000\s*\n)',
                   r'\g<1>FM_RX_ATDC_TH = 6500\n', s)
if n != 1:
    print("fm_cust.cfg FM_RX_ATDC_TH: UNEXPECTED (%d matches) - vendor file changed?" % n)
    sys.exit(1)

open(p, 'w').write(s)
print("fm_cust.cfg: RSSI -269, SMG 3000, ATDC 6500 (applied)")
EOF

bash "$MY_DIR"/setup-makefiles.sh
