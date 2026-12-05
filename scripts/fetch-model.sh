#!/usr/bin/env bash
# Fetch the Phonon-2.5 SPHN2 model container into models/ and verify its SHA-256.
#
#   scripts/fetch-model.sh                  # download the prebuilt container (173,342,720 bytes)
#   scripts/fetch-model.sh --from-upstream  # rebuild it from FermionResearch/Phonon-2.5 on Hugging Face
#
# Both paths end with the same file, byte for byte.
set -euo pipefail
cd "$(dirname "$0")/.."

SPHN2_SHA=07f59019121857fee19e07398356e6c9ce4051f6b6b00bf69b64e13469ca7955
SPHN1_SHA=c7d89b708051ca9a6cf0c82b4d7a96843570b32871b0e7f8e1952660fb275c3c
HF_REV=2af4bb8ccceb66a8ce06c4081bb968f1802c1e58
PREBUILT_URL="https://dl.stella.sh/models/dictation/phonon-2.5/${SPHN2_SHA}/phonon-2.5.sphn"
OUT=models/phonon-2.5-v2.sphn

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
check() { local got; got=$(sha "$1"); if [ "$got" != "$2" ]; then echo "SHA-256 mismatch for $1: got $got, want $2" >&2; exit 1; fi; echo "ok  $1  $got"; }

mkdir -p models
if [ -f "$OUT" ] && [ "$(sha "$OUT")" = "$SPHN2_SHA" ]; then echo "ok  $OUT already present"; exit 0; fi

if [ "${1:-}" = "--from-upstream" ]; then
  command -v uv >/dev/null || { echo "needs uv (https://docs.astral.sh/uv/) to run fermion-research's .fsq unpacker" >&2; exit 1; }
  work=models/upstream
  mkdir -p "$work"
  curl -fL --retry 3 -o "$work/phonon-2.5.fsq" \
    "https://huggingface.co/FermionResearch/Phonon-2.5/resolve/${HF_REV}/phonon-2.5.fsq"
  uv run --no-project --python 3.12 --with fermion-research==0.2.15 python -I -c \
    "import sys; from fermion._speech._fsq import unpack; unpack(sys.argv[1], sys.argv[2])" \
    "$work/phonon-2.5.fsq" "$work/unpacked"
  cargo build --release
  ./target/release/stella-phonon-cli pack "$work/unpacked" models/phonon-2.5-v1.sphn
  check models/phonon-2.5-v1.sphn "$SPHN1_SHA"
  ./target/release/stella-phonon-cli pack-v2 models/phonon-2.5-v1.sphn "$OUT"
else
  curl -fL --retry 3 -o "$OUT.part" "$PREBUILT_URL"
  mv "$OUT.part" "$OUT"
fi
check "$OUT" "$SPHN2_SHA"