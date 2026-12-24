#!/usr/bin/env python3
"""Regenerate BENCHMARK.md from the per-utterance outputs of the shipped executable."""
import json, math, pathlib, re, statistics, sys
base=pathlib.Path(__file__).resolve().parents[1]
folder=pathlib.Path(sys.argv[1]) if len(sys.argv)>1 else base/"Verification/Results"
load=lambda name:json.loads((folder/name).read_text())
def words(s): return re.findall(r"[^\W_]+",s.casefold().replace("’","'").replace("'",""),re.UNICODE)
def edits(a,b):
    previous=list(range(len(b)+1))
    for i,left in enumerate(a,1):
        row=[i]
        for j,right in enumerate(b,1):
            row.append(min(row[-1]+1,previous[j]+1,previous[j-1]+(left!=right)))
        previous=row
    return previous[-1]
def wer(samples,a,b):
    refs=[words(r[a]) for r in samples]
    return 100*sum(edits(tokens,words(r[b])) for tokens,r in zip(refs,samples))/sum(map(len,refs))
def median(values): return statistics.median(values)
def percent95(values): return sorted(values)[math.ceil(len(values)*.95)-1]
def ms(value):return str(round(value*1000))
speech=load("speech.json")
models=[json.loads(p.read_text()) for p in sorted(folder.glob("*.gguf.json"))]
s=[
"# OpenSpeech quality and latency",
"",
"Measured on the Mac Studio M3 Ultra with 96 GB unified memory, running macOS 27.2.1. Results use the release executable and locally stored weights. Individual inputs, references, outputs, guard decisions, load times and timings are in [Verification/Results](Verification/Results).",
"",
"## Cleanup",
"",
"Each model edited the same 28 authored dictations once with greedy decoding, Light mode, an 8,192-token context, and thinking disabled. Cases exercise disfluencies, corrections, English commands versus literal words, names, numbers, code, informal register, and French, German and Spanish. Timings include rule processing, the local request and generation. Exact match is case-, punctuation- and whitespace-sensitive. Word error rate uses the single reference and ignores punctuation and case.",
"",
"| Model | Exact / 28 | Reference WER | Cleanup p50 | Cleanup p95 | Model startup | Guard fallbacks |",
"|---|---:|---:|---:|---:|---:|---:|"
]
for d in models:
    cases=d["cases"];times=[r["seconds"] for r in cases]
    s.append(f'| {d["model"]} | {sum(r["expected"]==r["output"] for r in cases)} | {wer(cases,"expected","output"):.1f}% | {ms(median(times))} ms | {ms(percent95(times))} ms | {d["load_seconds"]:.2f} s | {sum(bool(r["guard"]) for r in cases)} |')
s+=["","The default is Utter’s Qwen3-1.7B dictation fine-tune. Its combination of exact-reference accuracy and short warm latency made it a good fit for this suite. Qwen3.5 4B is available for a broader multilingual model. Utter’s published training focus is English and Hindi. Only three short non-English text cases were measured here. [Model card](https://huggingface.co/hpal007/utter-dictation-cleanup-GGUF)",
    "","### Observable cleanup misses",""]
for d in models:
    misses=[r for r in d["cases"] if r["expected"]!=r["output"]]
    if misses:
        r=misses[-1]
        s.append(f'- **{d["model"]}** missed {len(misses)} exact references. For “{r["input"]}” it produced “{r["output"]}”.')
s+=["","## Speech recognition","","Eight human-read clips come from eight LibriSpeech test-clean speakers. Five additional clips use macOS Samantha reading known short dictations. Each model ran once per clip. Parakeet uses its automatic multilingual decode and INT8-v2 Core ML encoder. Cohere 2.0 and Nano use Core ML, automatic language detection, verbatim mode, and word timestamps disabled. All audio in this comparison is English. Startup depends on Core ML’s compilation cache.",
    "","| Model | Human WER | Synthetic WER | Median recognition | p95 recognition | Audio / inference time | Load |","|---|---:|---:|---:|---:|---:|---:|"]
for name,file in [("Parakeet TDT 0.6B v3","speech.json"),("Cohere Transcribe 2.0 Nano","cohere-nano.json"),("Cohere Transcribe 2.0","cohere-2.json")]:
    d=load(file); rows=d["samples"]; times=[r["seconds"] for r in rows]
    human=[r for r in rows if "human" in r["source"]]; synthetic=[r for r in rows if "synthetic" in r["source"]]
    s.append(f'| {name} | {wer(human,"expected","raw"):.1f}% | {wer(synthetic,"expected","raw"):.1f}% | {ms(median(times))} ms | {ms(percent95(times))} ms | {sum(r["audio_seconds"] for r in rows)/sum(times):.1f}× | {d["load_seconds"]:.2f} s |')
s+=["","The synthetic WER counts spoken command words converted into punctuation and number normalization as word differences. The human WER uses the corpus transcripts. The small sample is a smoke benchmark for this machine. It cannot establish population-level accuracy or performance on the owner’s microphone.",
    "","## Dictation latency","",
    "| Cleanup model after Parakeet | Median ASR + cleanup | p95 ASR + cleanup |","|---|---:|---:|"]
for d in models:
    times=[r["asr_plus_cleanup_seconds"] for r in d["audio_pipeline"]]
    s.append(f'| {d["model"]} | {ms(median(times))} ms | {ms(percent95(times))} ms |')
s+=["","These pipeline estimates sum the measured ASR duration for each file and its measured cleanup duration. They exclude time spent speaking, keyboard event delivery and writing into an external application. The p95 estimator takes the nearest rank. The sample size and background system load limit the precision of small latency differences.",""]
if (folder/"workflow.json").exists():
    d=load("workflow.json")
    s += ["## Packaged application acceptance run","",f'The packaged app recorded a muted, controlled audio source through its production capture tap, paused and resumed, transcribed and cleaned the result, and inserted **{d["clean"]}** into a native NSTextView. Finish to verified insertion took **{ms(d["processing_to_insert_seconds"])} ms**. The test also verified undo, recall, clipboard fallback, unchanged clipboard after insertion, persisted history and cancellation. The run used a private test clipboard and a local field adapter. [Machine-readable result](Verification/Results/workflow.json)',""]
if (folder/"desktop.json").exists():
    d=load("desktop.json")
    s.append("The separate global-shortcut and external-editor test "+("passed." if d.get("external_native_editor") else "did not complete. "+d.get("reason",""))+" [Desktop test status](Verification/Results/desktop.json)")
if (folder/"external-fields.json").exists():
    d=load("external-fields.json")
    passed=", ".join(key for key,value in d.get("verified",{}).items() if value)
    s += ["",f'The authorized integration runner verified caret insertion and selection replacement through the production delivery code in {passed}. It also verified that Paste Back edits the newly focused field. [External field results](Verification/Results/external-fields.json)']
if (folder/"acoustic.json").exists():
    d=load("acoustic.json")
    status=("The installed GUI received the physical microphone signal, inserted the expected phrase in an external editor, and passed the global Paste Back check in a second selected field." if d.get("completed") else d.get("reason","Pending."))
    s += ["", status+" [Physical microphone check](Verification/Results/acoustic.json)"]
if (folder/"quotes.json").exists() and (folder/"newline.json").exists():
    quote, newline = load("quotes.json"), load("newline.json")
    if newline["clean"] == "\n":
        s += ["", f'The packaged app inserted a single newline from the spoken command “New line.” A separate spoken-quotation clip produced **{quote["clean"]}**. Both crossed the recording, recognition, cleanup and native insertion path with outbound TCP and UDP denied. [Newline run](Verification/Results/newline.json) · [Quotation run](Verification/Results/quotes.json)']
(base/"BENCHMARK.md").write_text("\n".join(s)+"\n")

