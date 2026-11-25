#!/bin/bash
# Remove TGLDmic: ESP kext + Kernel>Add entry, -tgldmic from boot-args, and the HAL plug-in.
#   sudo tools/uninstall.sh --yes ["/Volumes/NO NAME"]
# config.plist is backed up first and validated after the edit; on any doubt it is restored unchanged.
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "uninstall: $*" >&2; exit 1; }
[ "${1:-}" = "--yes" ] || die "this edits the OpenCore config and the ESP: re-run with --yes"
shift || true
[ "$(id -u)" -eq 0 ] || die "run with sudo"

esp="${1:-}"
if [ -z "$esp" ]; then
    for c in "/Volumes/NO NAME" /Volumes/EFI /Volumes/OPENCORE; do
        if [ -f "$c/EFI/OC/config.plist" ]; then esp="$c"; break; fi
    done
fi

plugdir=/Library/Audio/Plug-Ins/HAL
if [ -d "$plugdir/TGLDmic.driver" ]; then
    rm -rf "$plugdir/TGLDmic.driver"
    echo "removed $plugdir/TGLDmic.driver"
fi
killall coreaudiod 2>/dev/null || true

if [ -z "$esp" ] || [ ! -f "$esp/EFI/OC/config.plist" ]; then
    echo "uninstall: ESP not mounted - skipping kext/boot-arg removal (pass the mount point next time)" >&2
    exit 0
fi

cfg="$esp/EFI/OC/config.plist"
stamp=$(date +%Y%m%d-%H%M%S)
backup="$PWD/esp-backup-$stamp"
mkdir -p "$backup"
cp "$cfg" "$backup/config.plist"
echo "backup: $backup/config.plist"

pb=/usr/libexec/PlistBuddy
nvr=":NVRAM:Add:7C436110-AB2A-4BBB-A880-FE41995C9F82"

# boot-args: drop -tgldmic and keep every other argument in its original order.
if args=$("$pb" -c "Print $nvr:boot-args" "$cfg" 2>/dev/null); then
    new=$(printf '%s\n' "$args" | tr ' ' '\n' | grep -vx -- '-tgldmic' | paste -sd ' ' -)
    "$pb" -c "Set $nvr:boot-args $new" "$cfg" >/dev/null
    echo "boot-args: '$args' -> '$new'"
fi

# Kernel > Add: delete entries whose BundlePath is TGLDmic.kext (highest index first).
if "$pb" -c "Print :Kernel:Add" "$cfg" >/dev/null 2>&1; then
    for i in $(python3 - "$cfg" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
print(' '.join(str(i) for i, e in reversed(list(enumerate(d.get('Kernel', {}).get('Add', []))))
               if e.get('BundlePath') == 'TGLDmic.kext'))
PY
    ); do
        "$pb" -c "Delete :Kernel:Add:$i" "$cfg" >/dev/null
        echo "removed Kernel>Add entry $i (TGLDmic.kext)"
    done
fi

if plutil -lint "$cfg" >/dev/null; then
    echo "config.plist valid"
else
    cp "$backup/config.plist" "$cfg"
    die "edited config.plist failed plutil -lint; original restored"
fi

rm -rf "$esp/EFI/OC/Kexts/TGLDmic.kext"
sync
echo "removed $esp/EFI/OC/Kexts/TGLDmic.kext"
echo "Reboot to unload the kext."
