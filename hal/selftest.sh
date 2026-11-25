#!/bin/bash
# Two-second capture straight from the kext (no Core Audio). Fails if the pipeline stops producing
# frames or if the signal is already clipping, so `make test` catches a broken replay/gain early.
set -uo pipefail
cd "$(dirname "$0")"

BIN=build/tgldmic-probe
[ -x "$BIN" ] || { echo "FAIL: $BIN not built (make)"; exit 1; }

WAV=$(mktemp -t tgldmic-selftest)
OUT=$("$BIN" 2 "$WAV" 2>&1)
RC=$?
rm -f "$WAV"
printf '%s\n' "$OUT"

[ $RC -eq 0 ] || { echo "FAIL: probe exited $RC"; exit 1; }
printf '%s\n' "$OUT" | grep -q '^start: 0x0' || { echo "FAIL: pipeline did not start"; exit 1; }
printf '%s\n' "$OUT" | grep -q 'stats: watchdog restarts' || echo "note: kext has no stats method (older than 0.8.0)"

frames=$(printf '%s\n' "$OUT" | sed -n 's/^captured \([0-9]*\) frames.*/\1/p')
[ -n "${frames:-}" ] || { echo "FAIL: no frame count"; exit 1; }
awk -v f="$frames" 'BEGIN { if (f < 94000 || f > 98000) { printf "FAIL: %d frames, expected ~96000 (2 s at 48 kHz)\n", f; exit 1 } }' || exit 1

peak=$(printf '%s\n' "$OUT" | awk '/ch0: rms/ { print $(NF-1) }')
awk -v p="${peak:-0}" 'BEGIN { if (p > 0.0) { printf "FAIL: ch0 peak %.1f dBFS is clipping\n", p; exit 1 } }' || exit 1

echo "PASS: ${frames} frames, ch0 peak ${peak} dBFS"
