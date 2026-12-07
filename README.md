# phonon-engine

A from-scratch, pure-Rust CPU inference engine for the
[Phonon-2.5](https://huggingface.co/FermionResearch/Phonon-2.5) speech recognition model
(Parakeet-TDT 0.6B v3 architecture, five-value weights, 25 European languages). Built for
real-time dictation on ordinary laptops and desktops, with no GPU.

- No C/C++ code, Python, PyTorch or ONNX Runtime at run time. Dependencies: `serde`, `serde_json`, `libc` (Unix).
- Runtime-dispatched SIMD: AVX-512 VNNI, AVX-VNNI, AVX2, AArch64 NEON, and a scalar fallback.
- SPHN2 model container: 173.3 MB, lossless (bit-exact with the upstream weights), streamed layer by
  layer from disk with direct I/O, so the process stays under ~100 MiB of RAM and loads in ~0.03–0.05 s.
- Streaming sessions encode speech in the background while you talk, so the text is usually ready
  within milliseconds of key-up.

Linux and Windows on x86-64 are the measured targets. AArch64 builds and dispatches to NEON.

## Results

40 clips, 326.06 s of audio, 8 languages including noisy English ([fixtures](fixtures/phonon-40clip/SOURCES.md)).
Model `phonon-2.5-v2.sphn` (SHA-256 `07f59019…a7955`), `--threads 8`, each run its own process.

**AMD Ryzen 9 9950X3D (Zen 5, AVX-512 VNNI), Linux, NVMe, 8 threads, CPU only.** 8 batch runs and 5 real-time runs,
2026-12-05, two engine revisions back to back (no difference beyond run-to-run noise):

| | Batch | Real-time streaming |
|---|---:|---:|
| Speed | **126–150× real time** (median run 145.7×) | — |
| Median clip decode | 51–65 ms | — |
| Key-up to text, median / p90 | — | **0.1 ms** / 55–117 ms |
| Peak RSS | 82–86 MiB | **68–72 MiB** |
| Model load | 0.030–0.041 s | 0.030–0.041 s |
| WER, all 40 / English 25 | 3.144% / 1.778% | 3.265% / 2.000% |

Batch transcripts are identical on every run. Re-checked 2026-12-06 at the published revision:
135.0×, median clip 55.9 ms, peak RSS 85.4 MiB, load 0.041 s, all 40 transcripts unchanged. Fast (unpaced) streaming of four 19–49 s
multi-sentence dictations: key-up 46–76 ms.

Notes
- **Batch RTFx** = audio seconds ÷ decode seconds over the 40 clips after two warm-up runs, clips preloaded.
- **Key-up** = time from the last audio chunk to final text, with audio pushed in 20 ms chunks at real-time pace
  (`--realtime`). Clips that end mid-speech (no trailing silence) can take longer than clips that end in a pause.
- **Peak RSS** is the process high-water mark (Linux `VmHWM`, Windows peak working set). Batch peak is higher
  than streaming peak because the batch bench holds all 40 clips (21 MB of f32 audio) in memory.
- **Model load** is `PhononEngine::load` only, not process start to first text.
- RTFx moves about ±10% between runs with background load; compare runs taken back to back.

## Build

Requires a stable Rust toolchain with edition 2024 (1.85 or newer; tested with 1.100).

```bash
cargo build --release
# binary: target/release/stella-phonon-cli
```

## Get the model

```bash
scripts/fetch-model.sh                  # prebuilt SPHN2 container -> models/phonon-2.5-v2.sphn (SHA-256 checked)
scripts/fetch-model.sh --from-upstream  # or rebuild it from FermionResearch/Phonon-2.5 on Hugging Face (needs uv)
```

`--from-upstream` downloads `phonon-2.5.fsq` at a pinned Hugging Face revision, unpacks it with
`fermion-research`, then runs `stella-phonon-cli pack` (→ SPHN1, SHA-256 `c7d89b70…275c3c`) and `pack-v2`
(→ SPHN2). Packing is deterministic, so both paths produce the same file.

## Transcribe a WAV

16 kHz WAV, 16-bit PCM or 32-bit float, mono or multi-channel (downmixed).

```bash
./target/release/stella-phonon-cli transcribe models/phonon-2.5-v2.sphn fixtures/phonon-40clip/libri_test_clean_00.wav
# Concord returned to its place amidst the tents,
```

Text goes to stdout; load time, SIMD tier, threads, decode time and peak RSS go to stderr.

## Reproduce the benchmark

```bash
scripts/bench.sh               # build, fetch the model if missing, run batch + real-time streaming at 8 threads
THREADS=16 scripts/bench.sh    # any thread count
```

Or run the two parts directly:

```bash
# batch RTFx
./target/release/stella-phonon-cli bench models/phonon-2.5-v2.sphn fixtures/phonon-40clip --threads 8 --out batch.json
# real-time streaming key-up (takes ~6 minutes: the audio is played at 1x)
./target/release/stella-phonon-cli bench-stream models/phonon-2.5-v2.sphn fixtures/phonon-40clip --realtime --stream-only --threads 8 --out stream.json
# fast streaming (no pacing) + four 25–49 s multi-sentence dictations, streaming vs batch
./target/release/stella-phonon-cli bench-stream models/phonon-2.5-v2.sphn fixtures/phonon-40clip --threads 8
```

The JSON reports carry per-clip timings and transcripts next to the reference text, so WER can be
computed from them.

## Library

```rust
use std::path::Path;
use std::sync::Arc;
use stella_phonon::{PhononEngine, SessionConfig};

let engine = Arc::new(PhononEngine::load(Path::new("models/phonon-2.5-v2.sphn"), None)?);

// One-shot: 16 kHz mono i16 (or f32 in [-1, 1] via transcribe_f32)
let tr = engine.transcribe_i16(&pcm_i16);
println!("{}", tr.text);

// Streaming dictation: push audio as it arrives, finish on key-up
let mut session = engine.start_session_with(SessionConfig::default());
session.push_pcm_i16(&chunk_20ms);
let final_tr = session.finish();
```

`PhononEngine::load` accepts SPHN2 (`.sphn` v2), SPHN1 (`.sphn` v1, fully resident, ~490–560 MB RAM) or an
unpacked Fermion directory (`model.fermion` + `config.json`). Results include word timestamps.

## Tuning

| Variable | Effect |
|---|---|
| `STELLA_PHONON_THREADS=N` | Worker threads. Default: physical cores that share the main L3 (skips low-power E-cores without L3, which stall the sync barriers). |
| `STELLA_PHONON_TIER=avx512-vnni\|avx-vnni\|avx2\|neon\|scalar` | Force a SIMD tier (must be supported by the CPU). |

On SPHN2 load the engine times a short direct read: on rotational, buffered-only or slow (<400 MiB/s) storage
it keeps all layers resident instead (~186 MiB RSS, no per-utterance I/O).

## How it works

- `kernels.rs`, `simd_ops.rs`: five-value int8 GEMM/GEMV microkernels (AVX-512 VNNI `MR=6×NR=4`, AVX-VNNI `MR=3×NR=4`,
  AVX2 `vpmaddubsw` with overflow-free `Q_MAX=64`, NEON `vqtbl1q_s8`), fused TDT joint + argmax.
- `sphn.rs`: SPHN1, 8-way interleaved 12-bit rANS with KL-divergence k-means contexts; 155,821,949 bytes, bit-exact.
- `sphn2.rs`, `sm2.rs`, `layer_io.rs`: SPHN2, 4 KiB-aligned `[1-bit mask + 2-bit value]` layers (1.98 bits/weight)
  read double-buffered with `O_DIRECT` / `FILE_FLAG_NO_BUFFERING` (no OS page cache), BMI2 `pdep` unpack.
- `infer.rs`: FastConformer encoder (time-tiled subsampling, relative-position attention) and TDT greedy decode.
- `stream.rs`: streaming sessions with incremental mel and speculative background encoding of finished clauses.
- `pool.rs`: spin/park thread pool pinned to L3-sharing physical cores (Linux sysfs, Windows `GetLogicalProcessorInformationEx`).

## Licence

The engine code is licensed under either of [Apache License, Version 2.0](LICENSE-APACHE) or
[MIT](LICENSE-MIT), at your option. Unless you state otherwise, any contribution you submit for inclusion
is dual-licensed the same way, without additional terms.

The model weights are CC-BY-4.0 from Fermion Research and NVIDIA and are not in this repository; see
[NOTICE](NOTICE) for attribution and [fixtures/phonon-40clip/SOURCES.md](fixtures/phonon-40clip/SOURCES.md) for the
benchmark audio.

Made by FROMYOU, LLC.