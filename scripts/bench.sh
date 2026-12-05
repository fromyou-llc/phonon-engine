#!/usr/bin/env bash
# Reproduce the 40-clip Phonon-2.5 benchmark (batch RTFx + real-time streaming key-up, peak RSS, model load).
#
#   scripts/bench.sh            # 8 threads, the published configuration
#   THREADS=16 scripts/bench.sh
#
# Writes results/<host>-<date>/{batch,stream-realtime}.json and .log. Every run is its own process,
# so peak RSS and model load are per run. Close other heavy work first: RTFx moves +-10% with load.
set -euo pipefail
cd "$(dirname "$0")/.."

THREADS="${THREADS:-8}"
MODEL="${MODEL:-models/phonon-2.5-v2.sphn}"
FIX=fixtures/phonon-40clip
BIN=./target/release/stella-phonon-cli
OUT="results/$(hostname -s 2>/dev/null || hostname)-$(date -u +%Y%m%dT%H%M%SZ)"

[ -f "$MODEL" ] || scripts/fetch-model.sh
cargo build --release
mkdir -p "$OUT"

{
  echo "date_utc: $(date -u +%FT%TZ)"
  echo "commit: $(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "threads: $THREADS"
  if [ -r /proc/cpuinfo ]; then grep -m1 'model name' /proc/cpuinfo; else sysctl -n machdep.cpu.brand_string 2>/dev/null || true; fi
} | tee "$OUT/env.txt"

echo; echo "== 1/2 batch: 40 clips, 326.06 s of audio (2 warm-up runs, clips preloaded) =="
"$BIN" bench "$MODEL" "$FIX" --threads "$THREADS" --out "$OUT/batch.json" 2>&1 | tee "$OUT/batch.log" \
  | grep -E 'loaded in|RTFx|Peak RSS'

echo; echo "== 2/2 real-time streaming: 20 ms chunks paced at 1x, key-up = finish() latency (~6 min) =="
"$BIN" bench-stream "$MODEL" "$FIX" --realtime --stream-only --threads "$THREADS" --out "$OUT/stream-realtime.json" 2>&1 \
  | tee "$OUT/stream-realtime.log" | grep -E 'loaded in|median key-up|Peak RSS|trailing|abrupt'

echo; echo "Results in $OUT"