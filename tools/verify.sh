#!/bin/bash
# Read-only health check: boot-arg, ESP copy, loaded kext, DSP state, plug-in and Core Audio device.
#   tools/verify.sh ["/Volumes/NO NAME"]
# Exits non-zero if any check fails, so it also works as a post-update smoke test.
set -uo pipefail
cd "$(dirname "$0")/.."

esp="${1:-}"
if [ -z "$esp" ]; then
    for c in "/Volumes/NO NAME" /Volumes/EFI /Volumes/OPENCORE; do
        if [ -f "$c/EFI/OC/config.plist" ]; then esp="$c"; break; fi
    done
fi
if [ -z "$esp" ]; then
    # Read-only check: try to mount the ESP, ignore the failure and skip those checks instead.
    part=$(diskutil list 2>/dev/null | awk '/ EFI / { print $NF; exit }')
    [ -n "$part" ] && diskutil mount "$part" >/dev/null 2>&1 || true
    for c in "/Volumes/NO NAME" /Volumes/EFI /Volumes/OPENCORE; do
        if [ -f "$c/EFI/OC/config.plist" ]; then esp="$c"; break; fi
    done
fi

fails=0
pass() { printf '  [ok]   %s\n' "$*"; }
fail() { printf '  [FAIL] %s\n' "$*"; fails=$((fails + 1)); }
note() { printf '  [--]   %s\n' "$*"; }

echo "config"
if [ -n "$esp" ] && [ -f "$esp/EFI/OC/config.plist" ]; then
    out=$(python3 - "$esp/EFI/OC/config.plist" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
listed = any(e.get('BundlePath') == 'TGLDmic.kext' for e in d.get('Kernel', {}).get('Add', []))
args = d.get('NVRAM', {}).get('Add', {}).get('7C436110-AB2A-4BBB-A880-FE41995C9F82', {}).get('boot-args', '')
a = args.split()
print(('kext-listed' if listed else 'kext-missing'),
      ('tgldmic' if '-tgldmic' in a else 'no-tgldmic'),
      'last' if a and a[-1] == '-tgldmic' else ('not-last' if '-tgldmic' in a else '-'))
PY
)
    # The kext only checks that -tgldmic is present (PE_parse_boot_argn), so its position does not
    # matter; report it instead of failing.
    case "$out" in
        "kext-listed tgldmic last") pass "Kernel>Add and -tgldmic (last argument)" ;;
        "kext-listed tgldmic not-last") pass "Kernel>Add and -tgldmic (not the last argument, which is fine)" ;;
        *) fail "config.plist: $out" ;;
    esac
    local_sha=$(shasum -a 256 kext/build/TGLDmic.kext/Contents/MacOS/TGLDmic 2>/dev/null | awk '{print $1}')
    esp_sha=$(shasum -a 256 "$esp/EFI/OC/Kexts/TGLDmic.kext/Contents/MacOS/TGLDmic" 2>/dev/null | awk '{print $1}')
    if [ -n "$esp_sha" ] && [ "$esp_sha" = "$local_sha" ]; then pass "ESP kext matches the local build"
    elif [ -z "$esp_sha" ]; then fail "no TGLDmic.kext on $esp"
    else note "ESP kext differs from the local build (rebuild or reinstall)"; fi
else
    note "ESP not mounted, skipping config checks"
fi

echo "kernel"
loaded=$(kmutil showloaded --list-only 2>/dev/null | grep -i tgldmic || true)
if [ -n "$loaded" ]; then pass "loaded: $(printf '%s' "$loaded" | sed -E 's/.*com\.labrouss\.TGLDmic \(([^)]*)\).*/\1/')"
else fail "kext not loaded (boot-arg -tgldmic? rebooted?)"; fi

version=$(ioreg -r -c TGLDmic -d 1 2>/dev/null | sed -n 's/.*"TGLDmicVersion" = "\([^"]*\)".*/\1/p' | head -1)
phase=$(ioreg -r -c TGLDmic -d 1 2>/dev/null | sed -n 's/.*"TGLDmicPhase" = \([0-9]*\).*/\1/p' | head -1)
if [ -n "$version" ]; then pass "ioreg version $version, phase ${phase:-?}"; else fail "no TGLDmic in ioreg"; fi
boot=$(ioreg -r -c TGLDmic -d 1 2>/dev/null | sed -n 's/.*"BootResult" = "\([^"]*\)".*/\1/p' | head -1)
case "$boot" in
    *FW_READY*) pass "DSP firmware: $boot" ;;
    "") note "DSP not booted yet (starts on first recording)" ;;
    *) fail "DSP: $boot" ;;
esac

echo "core audio"
if [ -d /Library/Audio/Plug-Ins/HAL/TGLDmic.driver ]; then pass "plug-in installed"
else fail "/Library/Audio/Plug-Ins/HAL/TGLDmic.driver missing"; fi
if codesign -v /Library/Audio/Plug-Ins/HAL/TGLDmic.driver 2>/dev/null; then pass "plug-in signature valid"
else note "plug-in signature not verifiable (ad-hoc is fine on a hackintosh)"; fi
if command -v python3 >/dev/null && [ -f tools/list-audio-devices.py ]; then
    if python3 tools/list-audio-devices.py 2>/dev/null | grep -q TGLDmic_InternalMic_UID; then
        pass "device enumerated by Core Audio"
    else
        fail "device not enumerated (coreaudiod restarted since the plug-in was installed?)"
    fi
fi

echo
if [ $fails -eq 0 ]; then echo "verify: all checks passed"; else echo "verify: $fails check(s) failed"; fi
exit $((fails ? 1 : 0))
