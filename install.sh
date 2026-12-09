#!/bin/bash
# install.sh — install TGLDmic.kext to ESP and the Core Audio plugin.
set -euo pipefail
ESP=${1:-/Volumes/NO\ NAME}
HERE=$(cd "$(dirname "$0")" && pwd)
KEXT="$HERE/build/TGLDmic.kext"
[ -d "$KEXT" ] || KEXT="$HERE/TGLDmic.kext"
[ -d "$KEXT" ] || { echo "kext not found"; exit 1; }
cp -R "$KEXT" "$ESP/EFI/OC/Kexts/"
if [ -d "$HERE/TGLDmic.driver" ]; then
  sudo cp -R "$HERE/TGLDmic.driver" /Library/Audio/Plug-Ins/HAL/
fi
echo "Installed. Register TGLDmic.kext in config.plist Kernel > Add. Reboot."
