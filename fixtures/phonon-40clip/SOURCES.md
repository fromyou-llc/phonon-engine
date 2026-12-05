# phonon-40clip benchmark fixtures

40 clips, 326.06 s of 16 kHz mono 16-bit audio across 8 languages, used for every number in the
README. `manifest.json` lists each clip with its language, split, duration and reference text.

| Clips | Source | Licence |
|---|---|---|
| `libri_test_clean_*` (11), `libri_test_other_*` (8) | LibriSpeech ASR corpus, test-clean / test-other (V. Panayotov, G. Chen, D. Povey, S. Khudanpur, ICASSP 2015), https://www.openslr.org/12 | CC-BY-4.0 |
| `fleurs_nl_*` (3) | FLEURS, Dutch (Google), https://huggingface.co/datasets/google/fleurs | CC-BY-4.0 |
| `mls_{es,fr,de,it,pl,pt}_*` (12) | Multilingual LibriSpeech (Meta AI), https://www.openslr.org/94 | CC-BY-4.0 |
| `noisy_10db_00..02`, `noisy_5db_03..05` (6) | `libri_test_clean_00..02` and `_04..06` above, mixed with synthetic coloured Gaussian noise at 10 dB and 5 dB SNR | CC-BY-4.0 (derived from LibriSpeech) |

Changes: clips were selected, converted to 16 kHz mono 16-bit WAV, and (for `noisy_*`) mixed with
generated noise. Reference transcripts are the corpora's own.