#!/bin/bash
# install.sh — install TGLDmic.kext into the OpenCore ESP and the Core Audio plug-in.
#
#     sudo ./install.sh ["/Volumes/NO NAME"]
#
# This wrapper uses tools/install.sh when the repository build layout is present (kext/build +
# hal/build). Otherwise it installs the release layout: TGLDmic.kext and/or TGLDmic.driver next to
# this script. config.plist is backed up and checked, never rewritten; boot-args are not changed.
set -euo pipefail

die() { echo "install: $*" >&2; exit 1; }

HERE=$(cd "$(dirname "$0")" && pwd)

case "${1:-}" in
    -h|--help)
        cat <<'USAGE'
Usage: sudo ./install.sh [ESP_MOUNT_POINT]

  ESP_MOUNT_POINT  mounted EFI partition (default: auto-detect any mounted EFI/OC/config.plist)

Repository layout: uses tools/install.sh (kext/build + hal/build).
Release layout:    expects TGLDmic.kext and/or TGLDmic.driver next to this script.
USAGE
        exit 0 ;;
esac

# Prefer the maintained repository installer when its build outputs exist.
if [ -x "$HERE/tools/install.sh" ] && [ -d "$HERE/kext/build/TGLDmic.kext" ] && [ -d "$HERE/hal/build/TGLDmic.driver" ]; then
    exec "$HERE/tools/install.sh" "$@"
fi

[ "$(id -u)" -eq 0 ] || die "run with sudo: sudo ./install.sh [\"ESP mount\"]"

KEXT=""
for c in "$HERE/build/TGLDmic.kext" "$HERE/kext/build/TGLDmic.kext" "$HERE/TGLDmic.kext"; do
    [ -d "$c" ] && { KEXT="$c"; break; }
done
HAL=""
for c in "$HERE/hal/build/TGLDmic.driver" "$HERE/TGLDmic.driver"; do
    [ -d "$c" ] && { HAL="$c"; break; }
done
[ -n "$KEXT" ] || [ -n "$HAL" ] || die "nothing to install: build TGLDmic.kext/TGLDmic.driver first (make -C kext; make -C hal)"

find_esp() {
    local c
    if [ -n "${1:-}" ]; then
        [ -f "$1/EFI/OC/config.plist" ] && { echo "$1"; return 0; }
        return 1
    fi
    for c in "/Volumes/NO NAME" /Volumes/EFI /Volumes/OPENCORE /Volumes/*; do
        if [ -f "$c/EFI/OC/config.plist" ]; then echo "$c"; return 0; fi
    done
    return 1
}

ESP=$(find_esp "${1:-}") || die "OpenCore ESP not found. Mount your EFI partition first, or pass its mount point: sudo ./install.sh \"/Volumes/NO NAME\""
[ -f "$ESP/EFI/OC/config.plist" ] || die "$ESP has no EFI/OC/config.plist"

STAMP=$(date +%Y%m%d-%H%M%S)
BACKUP="$HOME/esp-backup-tgldmic-$STAMP"
mkdir -p "$BACKUP"; chmod 700 "$BACKUP"
cp "$ESP/EFI/OC/config.plist" "$BACKUP/config.plist"
echo "backup: $BACKUP"

if [ -n "$KEXT" ]; then
    KVER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$KEXT/Contents/Info.plist" 2>/dev/null || echo unknown)
    rm -rf "$ESP/EFI/OC/Kexts/TGLDmic.kext"
    ditto "$KEXT" "$ESP/EFI/OC/Kexts/TGLDmic.kext"
    sync
    SUM_SRC=$(shasum -a 256 "$KEXT/Contents/MacOS/TGLDmic" | awk '{print $1}')
    SUM_DST=$(shasum -a 256 "$ESP/EFI/OC/Kexts/TGLDmic.kext/Contents/MacOS/TGLDmic" | awk '{print $1}')
    [ "$SUM_SRC" = "$SUM_DST" ] || die "checksum mismatch after copying the kext"
    echo "kext -> $ESP/EFI/OC/Kexts/TGLDmic.kext (version $KVER, sha256 $SUM_DST)"

    # Check config.plist is ready without rewriting a boot-critical file.
    if ! python3 - "$ESP/EFI/OC/config.plist" "${KEXT##*/}" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
listed = any(e.get('BundlePath') == 'TGLDmic.kext' for e in d.get('Kernel', {}).get('Add', []))
args = d.get('NVRAM', {}).get('Add', {}).get('7C436110-AB2A-4BBB-A880-FE41995C9F82', {}).get('boot-args', '')
print(f"install: Kernel>Add TGLDmic.kext: {'yes' if listed else 'NO'}")
print(f"install: boot-args: {args}")
sys.exit(0 if listed and '-tgldmic' in args.split() else 1)
PY
    then
        echo "WARNING: config.plist does not list TGLDmic.kext and -tgldmic yet; add them before rebooting (docs/INSTALL.md)."
    fi
fi

if [ -n "$HAL" ]; then
    plugdir=/Library/Audio/Plug-Ins/HAL
    mkdir -p "$plugdir"
    if [ -d "$plugdir/TGLDmic.driver" ]; then
        rm -rf "/tmp/TGLDmic.driver.bak-$STAMP"
        mv "$plugdir/TGLDmic.driver" "/tmp/TGLDmic.driver.bak-$STAMP"
        echo "previous plug-in moved to /tmp/TGLDmic.driver.bak-$STAMP"
    fi
    ditto "$HAL" "$plugdir/TGLDmic.driver"
    chown -R root:wheel "$plugdir/TGLDmic.driver"
    xattr -dr com.apple.quarantine "$plugdir/TGLDmic.driver" 2>/dev/null || true
    killall coreaudiod 2>/dev/null || true
    echo "plug-in -> $plugdir/TGLDmic.driver (coreaudiod restarted)"
fi

echo
echo "Done. Reboot for the kext, then run tools/verify.sh (or check ioreg -r -c TGLDmic -d 1)."
