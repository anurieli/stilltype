# OpenSpeech quality and latency

Measured on the Mac Studio M3 Ultra with 96 GB unified memory, running macOS 27.2.1. Results use the release executable and locally stored weights. Individual inputs, references, outputs, guard decisions, load times and timings are in [Verification/Results](Verification/Results).

## Cleanup

Each model edited the same 28 authored dictations once with greedy decoding, Light mode, an 8,192-token context, and thinking disabled. Cases exercise disfluencies, corrections, English commands versus literal words, names, numbers, code, informal register, and French, German and Spanish. Timings include rule processing, the local request and generation. Exact match is case-, punctuation- and whitespace-sensitive. Word error rate uses the single reference and ignores punctuation and case.

| Model | Exact / 28 | Reference WER | Cleanup p50 | Cleanup p95 | Model startup | Guard fallbacks |
|---|---:|---:|---:|---:|---:|---:|
| Qwen3.5 · 0.8B | 23 | 8.6% | 63 ms | 384 ms | 0.67 s | 4 |
| Qwen3.5 · 2B | 24 | 5.6% | 81 ms | 121 ms | 0.92 s | 0 |
| Qwen3.5 · 4B | 26 | 3.1% | 139 ms | 209 ms | 1.43 s | 0 |
| Utter · 1.7B | 26 | 1.2% | 65 ms | 103 ms | 0.40 s | 3 |

The default is Utter’s Qwen3-1.7B dictation fine-tune. Its combination of exact-reference accuracy and short warm latency made it a good fit for this suite. Qwen3.5 4B is available for a broader multilingual model. Utter’s published training focus is English and Hindi. Only three short non-English text cases were measured here. [Model card](https://huggingface.co/hpal007/utter-dictation-cleanup-GGUF)

### Observable cleanup misses

- **Qwen3.5 · 0.8B** missed 5 exact references. For “Please send the draft to Ben, actually send it to Priya.” it produced “Please send the draft to Ben, actually send it to Priya.”.
- **Qwen3.5 · 2B** missed 4 exact references. For “Please send the draft to Ben, actually send it to Priya.” it produced “Please send the draft to Ben, actually send it to Priya.”.
- **Qwen3.5 · 4B** missed 2 exact references. For “Bitte sende den Bericht an Frau Müller.” it produced “Bitte senden Sie den Bericht an Frau Müller.”.
- **Utter · 1.7B** missed 2 exact references. For “Please send the draft to Ben, actually send it to Priya.” it produced “Actually, send the draft to Priya.”.

## Speech recognition

Eight human-read clips come from eight LibriSpeech test-clean speakers. Five additional clips use macOS Samantha reading known short dictations. Each model ran once per clip. Parakeet uses its automatic multilingual decode and INT8-v2 Core ML encoder. Cohere 2.0 and Nano use Core ML, automatic language detection, verbatim mode, and word timestamps disabled. All audio in this comparison is English. Startup depends on Core ML’s compilation cache.

| Model | Human WER | Synthetic WER | Median recognition | p95 recognition | Audio / inference time | Load |
|---|---:|---:|---:|---:|---:|---:|
| Parakeet TDT 0.6B v3 | 0.0% | 11.1% | 53 ms | 81 ms | 104.9× | 0.20 s |
| Cohere Transcribe 2.0 Nano | 0.0% | 11.1% | 108 ms | 227 ms | 42.6× | 14.91 s |
| Cohere Transcribe 2.0 | 0.0% | 11.1% | 621 ms | 819 ms | 8.7× | 7.40 s |

The synthetic WER counts spoken command words converted into punctuation and number normalization as word differences. The human WER uses the corpus transcripts. The small sample is a smoke benchmark for this machine. It cannot establish population-level accuracy or performance on the owner’s microphone.

## Dictation latency

| Cleanup model after Parakeet | Median ASR + cleanup | p95 ASR + cleanup |
|---|---:|---:|
| Qwen3.5 · 0.8B | 188 ms | 391 ms |
| Qwen3.5 · 2B | 137 ms | 365 ms |
| Qwen3.5 · 4B | 200 ms | 565 ms |
| Utter · 1.7B | 125 ms | 358 ms |

These pipeline estimates sum the measured ASR duration for each file and its measured cleanup duration. They exclude time spent speaking, keyboard event delivery and writing into an external application. The p95 estimator takes the nearest rank. The sample size and background system load limit the precision of small latency differences.

## Packaged application acceptance run

The packaged app recorded a muted, controlled audio source through its production capture tap, paused and resumed, transcribed and cleaned the result, and inserted **Hello, John.** into a native NSTextView. Finish to verified insertion took **178 ms**. The test also verified undo, recall, clipboard fallback, unchanged clipboard after insertion, persisted history and cancellation. The run used a private test clipboard and a local field adapter. [Machine-readable result](Verification/Results/workflow.json)

The separate global-shortcut and external-editor test did not complete. The test editor is no longer focused. [Desktop test status](Verification/Results/desktop.json)

The authorized integration runner verified caret insertion and selection replacement through the production delivery code in AppKit NSTextView, WebKit textarea. It also verified that Paste Back edits the newly focused field. [External field results](Verification/Results/external-fields.json)

The installed GUI received the physical microphone signal, inserted the expected phrase in an external editor, and passed the global Paste Back check in a second selected field. [Physical microphone check](Verification/Results/acoustic.json)

The packaged app inserted a single newline from the spoken command “New line.” A separate spoken-quotation clip produced **She said "hello".**. Both crossed the recording, recognition, cleanup and native insertion path with outbound TCP and UDP denied. [Newline run](Verification/Results/newline.json) · [Quotation run](Verification/Results/quotes.json)
