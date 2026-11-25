#!/bin/bash
# Two-second capture straight from the kext (no Core Audio). Fails if the pipeline stops producing
# frames or if the signal has reached full scale, so `make test` catches a broken replay/gain early.
# The probe reports levels to 0.01 dB and counts samples at full scale: the old 1-decimal peak test
# let a saturated 0.0 dBFS capture through, because it only failed when the peak was *above* 0.0.
set -uo pipefail
cd "$(dirname "$0")"

BIN=build/tgldmic-probe
[ -x "$BIN" ] || { echo "FAIL: $BIN not built (make)"; exit 1; }

# A peak within half a decibel of full scale means the DSP is being driven into its limit.
SAT_DB=-0.5
is_saturated() { awk -v p="$1" -v t="$SAT_DB" 'BEGIN { exit (p >= t) ? 0 : 1 }'; }

WAV=$(mktemp -t tgldmic-selftest)
OUT=$("$BIN" 2 "$WAV" 2>&1)
RC=$?
rm -f "$WAV"
printf '%s\n' "$OUT"

[ $RC -eq 0 ] || { echo "FAIL: probe exited $RC"; exit 1; }
printf '%s\n' "$OUT" | grep -q '^start: 0x0' || { echo "FAIL: pipeline did not start"; exit 1; }
printf '%s\n' "$OUT" | grep -q 'stats: watchdog restarts' || echo "note: watchdog counters unavailable (kext older than 0.8.0, or the new build is not loaded yet)"

frames=$(printf '%s\n' "$OUT" | sed -n 's/^captured \([0-9]*\) frames.*/\1/p')
[ -n "${frames:-}" ] || { echo "FAIL: no frame count"; exit 1; }
awk -v f="$frames" 'BEGIN { if (f < 94000 || f > 98000) { printf "FAIL: %d frames, expected ~96000 (2 s at 48 kHz)\n", f; exit 1 } }' || exit 1

ch0=$(printf '%s\n' "$OUT" | grep -m1 '^  ch0:')
[ -n "${ch0:-}" ] || { echo "FAIL: probe printed no channel levels"; exit 1; }
peak=$(printf '%s\n' "$ch0" | sed -n 's/.*peak *\([-0-9.]*\) *dBFS.*/\1/p')
clip=$(printf '%s\n' "$ch0" | sed -n 's/.*clip *\([0-9]*\).*/\1/p')
[ -n "${peak:-}" ] || { echo "FAIL: no peak level in probe output"; exit 1; }
[ -n "${clip:-}" ] || clip=0

[ "$clip" -gt 0 ] && { echo "FAIL: ch0 has $clip samples at full scale (DSP gain is clipping)"; exit 1; }
is_saturated "$peak" && { echo "FAIL: ch0 peak ${peak} dBFS is at full scale (saturation, limit ${SAT_DB} dBFS)"; exit 1; }

# Guard for the guard: the threshold must reject a clamped level and still accept a normal voice peak,
# so a future edit of SAT_DB cannot quietly turn saturation back into a pass.
for bad in 0.0 -0.01 -0.49; do
    is_saturated "$bad" || { echo "FAIL: saturation check accepts ${bad} dBFS"; exit 1; }
done
is_saturated -2.0 && { echo "FAIL: saturation check rejects a normal -2.00 dBFS peak"; exit 1; }

echo "PASS: ${frames} frames, ch0 peak ${peak} dBFS, ${clip} samples at full scale"
