#!/bin/bash
# Install the built TGLDmic.kext into the OpenCore ESP and the HAL plug-in into /Library.
#   sudo tools/install.sh ["/Volumes/NO NAME"]
# The config.plist is backed up to $HOME/esp-backup-tgldmic-<date>/ before anything is touched;
# boot-args are never modified (the script only reports whether -tgldmic is present).
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "install: $*" >&2; exit 1; }
warn() { echo "install: WARNING: $*" >&2; }

[ "$(id -u)" -eq 0 ] || die "run with sudo: sudo tools/install.sh [\"ESP mount\"]"
KEXT=kext/build/TGLDmic.kext
HAL=hal/build/TGLDmic.driver
[ -d "$KEXT" ] || die "build the kext first: make -C kext SDK=/path/to/MacKernelSDK"
[ -d "$HAL" ] || die "build the plug-in first: make -C hal"

find_esp() {
    for c in "/Volumes/NO NAME" /Volumes/EFI /Volumes/OPENCORE /Volumes/*; do
        if [ -f "$c/EFI/OC/config.plist" ]; then echo "$c"; return 0; fi
    done
    return 1
}

esp="${1:-}"
if [ -n "$esp" ] && [ ! -f "$esp/EFI/OC/config.plist" ]; then
    die "$esp has no EFI/OC/config.plist"
fi
[ -n "$esp" ] || esp=$(find_esp || true)
if [ -z "$esp" ]; then
    # Mount the EFI partition of the first disk that has one (the OpenCore ESP lives there).
    part=$(diskutil list 2>/dev/null | awk '/ EFI / { print $NF; exit }')
    [ -n "$part" ] && diskutil mount "$part" >/dev/null 2>&1 || true
    esp=$(find_esp || true)
fi
[ -n "$esp" ] || die "ESP not mounted; pass it: sudo tools/install.sh \"/Volumes/NO NAME\""
[ -f "$esp/EFI/OC/config.plist" ] || die "$esp has no EFI/OC/config.plist"

stamp=$(date +%Y%m%d-%H%M%S)
BACKUP_ROOT=${TGLDMIC_BACKUP_DIR:-$HOME}
mkdir -p "$BACKUP_ROOT"
backup="$BACKUP_ROOT/esp-backup-tgldmic-$stamp"
mkdir -p "$backup"; chmod 700 "$backup"
cp "$esp/EFI/OC/config.plist" "$backup/config.plist"
KEXT_SUM=$(shasum -a 256 "$KEXT/Contents/MacOS/TGLDmic" | awk '{print $1}')
HAL_SUM=$(shasum -a 256 "$HAL/Contents/MacOS/TGLDmic" | awk '{print $1}')
{
    echo "installed $(date)"
    echo "kext  $KEXT_SUM"
    echo "hal   $HAL_SUM"
} > "$backup/installed.txt"
echo "backup: $backup"

# OpenCore only loads the kext if it is listed in Kernel > Add; check that and the boot-arg instead of
# rewriting config.plist (a boot-critical file) behind the user's back.
python3 - "$esp/EFI/OC/config.plist" <<'PY' || warn "config.plist does not list TGLDmic.kext and -tgldmic yet - add them before rebooting (docs/INSTALL.md)"
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
listed = any(e.get('BundlePath') == 'TGLDmic.kext' for e in d.get('Kernel', {}).get('Add', []))
args = d.get('NVRAM', {}).get('Add', {}).get('7C436110-AB2A-4BBB-A880-FE41995C9F82', {}).get('boot-args', '')
print(f"install: Kernel>Add TGLDmic.kext: {'yes' if listed else 'NO'}")
print(f"install: boot-args: {args}")
sys.exit(0 if listed and '-tgldmic' in args.split() else 1)
PY

rm -rf "$esp/EFI/OC/Kexts/TGLDmic.kext"
ditto "$KEXT" "$esp/EFI/OC/Kexts/TGLDmic.kext"
sync
GOT_SUM=$(shasum -a 256 "$esp/EFI/OC/Kexts/TGLDmic.kext/Contents/MacOS/TGLDmic" | awk '{print $1}')
[ "$GOT_SUM" = "$KEXT_SUM" ] || die "checksum mismatch after copying the kext"
echo "kext -> $esp/EFI/OC/Kexts/TGLDmic.kext ($GOT_SUM)"

plugdir=/Library/Audio/Plug-Ins/HAL
mkdir -p "$plugdir"
if [ -d "$plugdir/TGLDmic.driver" ]; then
    rm -rf "/tmp/TGLDmic.driver.bak-$stamp"
    mv "$plugdir/TGLDmic.driver" "/tmp/TGLDmic.driver.bak-$stamp"
    echo "previous plug-in moved to /tmp/TGLDmic.driver.bak-$stamp"
fi
ditto "$HAL" "$plugdir/TGLDmic.driver"
HAL_DST_SUM=$(shasum -a 256 "$plugdir/TGLDmic.driver/Contents/MacOS/TGLDmic" | awk '{print $1}')
[ "$HAL_DST_SUM" = "$HAL_SUM" ] || die "checksum mismatch after copying the plug-in"
chown -R root:wheel "$plugdir/TGLDmic.driver"
xattr -dr com.apple.quarantine "$plugdir/TGLDmic.driver" 2>/dev/null || true
killall coreaudiod 2>/dev/null || true
echo "plug-in -> $plugdir/TGLDmic.driver (sha256 $HAL_DST_SUM, coreaudiod restarted)"

echo
echo "Reboot for the kext, then run tools/verify.sh"
