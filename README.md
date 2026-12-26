# OpenSpeech

<img src="Resources/Brand/logo.png" width="100" alt="OpenSpeech logo">

**Blazing-fast, private voice-to-text for Apple Silicon Macs.**

**Hold ⌥⌘, speak, and release to paste at your cursor.** OpenSpeech is an open-source alternative to Wispr Flow for Apple Silicon Macs. It recognizes speech and edits the transcript on your Mac. Both dictation models come in the app, so everyday dictation works offline from the first launch. A third, optional model [transforms a take](#transform-a-take) on request.

[**Download OpenSpeech 1.6.6 for Mac · 1.98 GB ZIP**](https://github.com/theopenstudio/openspeech/releases/download/v1.6.6/OpenSpeech-1.6.6-macOS-arm64.zip) · [Setup](#first-dictation) · [Spoken commands](#spoken-commands) · [Model choices](#models-and-writing) · [Troubleshooting](#troubleshooting)

![Record and Settings on hover](Verification/Widget/hover.png) → ![Live waveform and recording timer](Verification/Widget/waveform.png)

## Will it run on my Mac?

Open **Apple menu → About This Mac**. Check the chip, memory and macOS version.

| Check | What to look for |
|---|---|
| Chip | Apple M1 or later, including Pro, Max and Ultra. Apple Silicon versions of MacBook Air, MacBook Pro, Mac mini, iMac, Mac Studio and Mac Pro are eligible. The download is arm64 only. Intel Macs, iPhone, iPad, Windows and Linux are unsupported. |
| Operating system | macOS 15 Sequoia or later |
| Unified memory (RAM) | **16 GB recommended** for the default setup with other apps open. On an **8 GB** Mac, start with Verbatim or the optional 0.8B model if memory is tight. See [measurements](#models-and-writing) below. |
| Free disk space | Allow **5 GB** to download and unzip. The ZIP is 1.98 GB and the extracted app is about 2.10 GB. You can remove the ZIP after installation. Extra models and retained audio need additional space. |
| Audio input | A working microphone. On a desktop Mac, check that a USB mic, headset or display microphone is selected under **System Settings → Sound → Input**. |

The tested machine was an M3 Ultra Mac Studio with 96 GB of unified memory. The RAM guidance is an estimate. We haven’t established a minimum by testing 8 GB or 16 GB Macs.

## First dictation

1. **Install the app.** Download the ZIP above. If you’re on the releases page, choose **OpenSpeech-1.6.6-macOS-arm64.zip** under Assets. The two “Source code” archives are for developers. Double-click the ZIP, drag **OpenSpeech.app** to **Applications**, then open that copy.
2. **Handle the first launch.** Version 1.6 is ad-hoc signed and lacks Apple notarization. If macOS says it can’t verify the developer, first confirm that you downloaded the official release and trust it. After attempting to open the app, go to **System Settings → Privacy & Security → Open Anyway** and confirm. This applies to the unverified-developer prompt only. [Apple’s guide](https://support.apple.com/en-us/102445)
3. **Allow the microphone.** Click **Allow** when asked. In OpenSpeech, open **Settings → General** to check all three permission rows. If you missed a prompt, click **Enable** beside the relevant row.
4. **Enable Accessibility** for OpenSpeech under **System Settings → Privacy & Security**. On macOS 27, the pane may be called **Device Control and Data Access**. This lets OpenSpeech listen for shortcuts, identify the selected text and insert the result. If **Keyboard** still shows **Enable**, click it and allow **Input Monitoring** if prompted. Reopen OpenSpeech if macOS asks. [Apple’s permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac)
5. **Wait for “On-device models ready.”** Parakeet and Utter load automatically. You can skip the Models tab. The packaged app needs no account, API key, Terminal commands, Xcode, Python or separate model server.
6. **Try it in TextEdit.** Create a blank document and click inside it. Hold **Option + Command** together until the waveform appears. Say **“Hello comma John period”** and release either key. Keep the cursor in place while OpenSpeech finishes. You should see **Hello, John.** in the document and a brief **Pasted** confirmation above the Dock.

To try **Paste Back**, click a different text field and press **Control + Command + V**. The latest transcript goes at the new caret or replaces the selection. A saved correction takes precedence.

## Shortcuts and widget

| Action | Default | Availability |
|---|---|---|
| Hold to speak | ⌥ ⌘ | Press together to record, release to insert |
| Lock hands-free | ⌥ ⌘ Space | From idle or during a hold |
| Finish locked recording | ⌥ ⌘ tap | Recording or paused |
| Pause or resume | Widget controls | Hands-free recording or paused |
| Cancel | Esc | Recording, paused, transcribing, or cleaning |
| Paste Back | ⌃ ⌘ V | Idle |

**Settings → Shortcuts** records replacement chords and also offers tap-to-toggle. The default hold has a 65 ms arming interval to filter ordinary Option–Command shortcuts. Another key, an extra modifier or a pointer gesture disarms a pending hold. Once recording starts, ordinary typing passes through, including Space, Return, Backspace and Tab. Escape cancels the active dictation, with five seconds to keep it. Pause and resume can be assigned a shortcut with a modifier; by default, use the widget buttons.

For hands-free dictation, press Space while holding ⌥⌘, then release all three keys. Keep speaking and tap ⌥⌘ again or click the checkmark to finish.

The dormant widget sits above the Dock across Spaces. During capture it expands into a live audio waveform with elapsed time. Hover over the dormant widget for Record and Settings. The gear opens Settings, which includes permissions and shortcuts. These controls retract when the pointer leaves. Clicking Record starts a hands-free take. Pause, Resume and Finish are available during a hands-free take. Click the red × or press Esc to cancel the active take while recording, paused, transcribing or cleaning up. The widget then shows **Cancelling** and fills over five seconds. Click **Keep this recording** before it is full to carry on: a recording resumes hands-free, and a take already being processed is inserted as usual. The same countdown appears when the microphone disconnects or transcription fails; keeping the take then transcribes what was captured. Takes under two seconds are discarded at once. Pressing the dictation shortcut during the countdown finishes the take and inserts it as usual. Esc remains available alongside any custom cancel shortcut. Closing the studio window leaves the widget and global shortcuts running. In OpenSpeech 1.6.2 or later, press **Command-Q** while the studio window is active to quit the app. Use **Settings → General → Show menu bar icon** to hide or restore the status item. The widget gear and reopening OpenSpeech from Applications both open the studio. Right-click the widget for Settings, Quit and an active Undo Last Paste action.

## Spoken commands

Say the commands in English. The command parser runs before AI cleanup, so you can use spoken punctuation and layout even in Verbatim mode. The examples below show the formatting step. Light and Polished can also adjust capitalization and punctuation.

| Say | Result |
|---|---|
| Hello comma John period | Hello, John. |
| What is an Oxford comma question mark | What is an Oxford comma? |
| She said quote hello quote | She said "hello" |
| Note open parentheses beta close parentheses | Note (beta) |
| One new line two | One<br>two |
| First new paragraph Second | First<br><br>Second |
| Bullet point milk bullet point tea | • milk<br>• tea |
| Ship it. Wait until tomorrow scratch that | Ship it. |

- **Punctuation** — Say *comma*, *period* or *full stop*, *question mark*, *exclamation mark*, *colon* or *semicolon*. The parser handles common cases where recognition already added a mark.
- **Quotations** — Say *quote* twice in the same take to surround a phrase. You can also say *open quote* and *close quote*, *end quote* or *unquote*. Say *the word quote* when discussing the word itself.
- **Layout** — Say *new line* alone for a single break, at the end of a sentence to leave the cursor on the next line, or twice for a blank line. *Newline*, *next line* and *line break* also work. Say *the word new line* to keep the words. *Bullet point* creates a plain-text bullet.
- **Corrections** — Say *scratch that* to remove the preceding phrase in the current take. To undo text you already inserted, use **Undo Last Paste** within the undo window.

## Models and writing

OpenSpeech uses a different local model for each job:

| Job | Model | Download | When it runs |
|---|---|---:|---|
| Speech to text | Parakeet TDT 0.6B v3 | Included | Every take |
| Cleanup | Utter · 1.7B (or a Qwen3.5 model below) | Included | Every take in Light or Polished |
| Transform | Gemma 4 · E4B (QAT Q4) | 4.22 GB, optional | Only when you use [Transform](#transform-a-take) |

**Start with the defaults.** Parakeet TDT 0.6B v3 turns speech into text using Core ML. OpenSpeech applies spoken commands and your dictionary, then Utter Qwen3-1.7B edits the text locally using Metal. The selected cleanup model stays warm between dictations. The default pair took a median **125 ms** for recognition plus cleanup on 13 short recordings on the M3 Ultra. That timing excludes speaking and insertion. [Benchmark and examples](BENCHMARK.md)

### Choose how much editing you want

Go to **Settings → General → Cleanup**.

| Mode | What happens |
|---|---|
| Verbatim | Keeps the recognizer’s words, applies commands and dictionary entries, and skips the cleanup model. Uses the least memory. |
| Light (default) | Removes filler words and stutters, resolves clear self-corrections and makes small spelling, grammar and punctuation edits. |
| Polished | Also smooths sentence structure and flow. Review names, numbers and technical wording in History when precision matters. |

For example, *“Um, let’s schedule it for Tuesday, actually no, Wednesday at five period”* can become **“Let’s schedule it for Wednesday at five.”** The model is instructed to preserve the original language. OpenSpeech checks details such as numbers, negation and dictionary spellings and can fall back to the rule-based version. Ambiguous edits may still need correction.

### Transform a take

> New in 1.7.0. The 1.6.6 download above does not include it yet, so [build from source](#build-and-verify) to use it.

While recording hands-free, click the wand button. Recording stops and a small box asks what to do with what you said: *make this a short email*, *bullet points*, *translate to Hebrew*. Press Return to insert the result, or Return on an empty box to insert the take as usual. Esc cancels, with the usual five seconds to keep the recording.

This is the **Reshape** step. It runs on your Mac over a private socket. Download **Gemma 4 · E4B** under **Settings → Models** for the best results, especially outside English. OpenSpeech picks it automatically, and otherwise uses Qwen3.5 4B or 2B if one is installed. You do not need to **Select** it: that button changes the cleanup model. The model is loaded only while a take is being transformed. History keeps both what you said and the result. Check translations and rewritten facts before sending.

Gemma was picked on seven short rewrite requests run on an M3 Ultra (email, bullets, checklist, formal tone, grammar, one line and Hebrew translation). It answered in 0.1 to 1.0 s once loaded and used up to 4.29 GiB while loaded, on top of the dictation models. That is a small informal check, mainly judged on the Hebrew translation, so read results before sending them. [Details](RESEARCH.md#transform-model)

### Optional cleanup models

For a different model, finish the current recording, open **Settings → Models**, click **Download** beside one model, then **Select** when the download finishes. Wait for **On-device models ready**. Use Light or Polished to see the effect of changing models. To switch back, select **Utter · 1.7B**. Parakeet stays in place throughout.

| Cleanup model | Additional download | Observed peak RAM with Parakeet | When to try it |
|---|---:|---:|---|
| Utter · 1.7B | Included | 2.49 GiB | Start here for everyday dictation. Matched 26 of 28 reference edits. |
| Qwen3.5 · 0.8B | 533 MB | 0.99 GiB | Smallest cleanup model when memory is tight |
| Qwen3.5 · 2B | 1.28 GB | 1.67 GiB | Try a larger Qwen with less memory use than Utter in this test |
| Qwen3.5 · 4B | 2.74 GB | 3.28 GiB | Try a larger multilingual model if you have memory to spare |

These figures are the highest sampled sum of resident memory for OpenSpeech 1.6 and its child processes during one short “Hello, John” workflow per model. We sampled roughly every 100 ms on the 96 GB test Mac. Shared pages may count twice, and longer recordings, GPU allocations and other apps change total memory needs. The figures describe a single workload.

Only optional model downloads need internet access after installation. The app verifies each download against a pinned SHA-256 and stores it locally. Installed alternatives use disk space even while inactive. Check **Settings → Storage** for totals.

### Personalize the result

- In **Dictionary**, add a spoken form and a written form for a name, company, abbreviation, technical term or phrase. For example, map *project home* to a frequently used URL. Longer matches take priority.
- In **Settings → Profiles**, enable **Apply formatting by destination app**, click **Choose application…**, pick a style and click **Save**. You can use different styles for email, messaging, code, notes and AI prompts.
- To change the app itself, open the Swift package in Xcode or your preferred editor. The [command parser and cleanup prompts](Sources/DictationCore/Formatting.swift) are a starting point for changes with your AI coding assistant.

## Troubleshooting

| Symptom | What to do |
|---|---|
| Holding ⌥⌘ does nothing | Hold both keys until the waveform appears. Confirm all three rows in **Settings → General** are enabled. Check **Settings → Shortcuts** for changes or conflicts. |
| OpenSpeech is already enabled but shortcuts fail after updating | Quit OpenSpeech. In **Privacy & Security → Accessibility**, remove the old OpenSpeech entry and use **+** to add the copy in Applications. Turn it on and reopen the app. From 1.7.1, **Settings → Enable** clears the outdated entry for you. Ad-hoc builds need fresh approval after every update; builds signed with the same identity do not. |
| No speech is detected | Check **System Settings → Sound → Input**. Speak and confirm the input meter moves. Verify the app’s Microphone permission. |
| A preview appears instead of a paste | Click an editable field and press **⌃⌘V**. If the app cannot verify the field, use **Copy** and paste manually. Some web editors expose limited accessibility information. |
| A model won’t load | Check free space and open **Settings → Models → Retry model preparation** if shown. For a failed optional download, reconnect and retry or select bundled Utter. Verbatim can run with speech recognition alone. |
| You closed the window or hid the menu icon | Hover above the Dock and click the gear, or reopen OpenSpeech from Applications. Right-click the widget to quit. |

## Insertion and undo

OpenSpeech finds the focused input field and its current selection when transcription and cleanup finish. You can click a different field, move the cursor, switch pages or switch applications while dictating. The text goes to the editor focused at delivery time. OpenSpeech retries briefly if the focused editor is temporarily unavailable. For direct selected-text insertion, it verifies the current field and caret before editing without changing the clipboard. Terminal and web-style editors receive one native Paste event at their current caret. When possible, OpenSpeech verifies the new value and restores the previous clipboard while it still owns the temporary contents. It skips native Paste for concealed, unmaterializable or oversized clipboard contents.

If OpenSpeech finds no usable input field at delivery time, it opens a six-second preview above the Dock. The card shows the text, Copy, a dismiss button and a shrinking time bar. Clipboard fallback copies automatically when possible. A newer clipboard change during attempted delivery is preserved. A secure field also takes the clipboard path.

A confirmed paste flashes **Pasted** for under a second. If OpenSpeech sends native Paste without an accessible receipt, it flashes **Paste sent** and leaves the transcript available on the clipboard. If the selected field changes during the write itself, delivery can fall back to the clipboard. Check the field before using **⌃⌘V** to avoid inserting the same text twice.

![Clipboard fallback with a copy button and a countdown bar](Verification/Widget/fallback.png) Automatic insertion support depends on the target app’s macOS Accessibility implementation.

Undo targets the recorded field and inserted span. It checks the deadline, focus, expected full text and selection and restores replaced text where applicable. It never sends a global Command–Z. Choose **Undo Last Paste** from the menu bar or right-click the widget. The default window is five seconds. Adjust it from zero to 30 seconds in **Settings → General**.

## History and approved examples

**History** searches original and cleaned text, saved corrections, model and destination. Expand a record to inspect both versions, model, profile, mode, timings and duration. Give feedback, save a corrected version, then explicitly choose **Approve for export**. Editing a correction clears its approval.

**Export approved…** writes a UTF-8 JSONL file with one conversation per line. Each has system, user and assistant messages containing the editing prompt, original speech transcript and approved target. A thumbs-up alone does not approve a record. Approved corrections can become short style examples in later cleanup prompts. Two or more matching word/phrase corrections produce a dictionary suggestion for review. Training runs are separate from dictation. No model parameters change automatically.

Local files are under `~/Library/Application Support/OpenSpeech/`. Library.json stores history, settings, approval state and the dictionary. Models contains optional installed GGUFs. Temporary contains active takes. Completed, failed and cancelled takes are removed unless audio retention was enabled for a completed recording. The next launch clears interrupted temporary WAV files. Retained WAVs are accessible from History. Model downloads are the app’s outbound network operation. Inference calls use a filesystem Unix socket in a private directory.

## Memory and CPU use

The bottom of the menu bar menu shows what OpenSpeech and its cleanup model are using now, plus the peak memory since launch. Readings are taken every five seconds, or every second while the menu is open. They stay on your Mac and are not saved.

| Meter | Green | Orange | Red |
|---|---|---|---|
| Memory | Under 3 GB | 3 GB | 5 GB |
| CPU, 1 minute average | Under 40% | 40% | 100% |

CPU is measured like Activity Monitor: 100% is one full core. On Macs with less than about 12 GB of memory, the memory limits drop to 25% and 40% of what is installed. The larger 4B cleanup model can sit in orange during normal use. GPU use is not shown.

## Feedback, storage and deletion

Open **Feedback** to save a private problem report or idea. Each note records the app version. Transcription-specific ratings, corrections and approval for training live in **History**.

**Settings → Storage** shows file sizes for recordings, the local library, diagnostics, temporary audio and models, with a combined total. Expand an entry in History to delete its audio while keeping the text and approval, or delete the dictation and its recording together. Storage also provides bulk deletion. Every deletion asks for confirmation. Files you exported elsewhere remain under your control.

The optional local diagnostics contain event times, matched actions, model identity, processing durations, permission state and delivery outcomes such as a missing field or changed target. They exclude transcript text, audio and clipboard contents. View recent events, reveal the JSONL files, switch logging off or clear the logs in Storage. The current and previous log files together are capped at approximately 1 MiB.

## Build and verify

The source uses Swift Package Manager with a pinned FluidAudio commit. This release was built on arm64 macOS 27.2.1 with Swift 6.4.4 and Apple Command Line Tools. Minimum deployment target is macOS 15. The builder signs with a self-signed local identity. The app has not been Developer ID signed or notarized.

From this source directory, use a cache and output path you own. The first build needs network access for pinned source, runtime and model files.

```sh
python3 Scripts/build-app.py --cache "$PWD/.cache" --output "$PWD/dist/OpenSpeech.app"
python3 Scripts/fixtures.py "$PWD/Verification"
swift test -c release --scratch-path "$PWD/.cache/build"
```

The builder verifies the runtime archive and model files, collects the required dylibs, compiles the worker supervisor, generates the icon, and signs and verifies the app. By default it signs with a self-signed identity that it creates on first use in `~/.config/openspeech-signing`, in its own keychain. macOS ties Accessibility approval to the signature, so reusing this identity keeps shortcuts working across builds. Keep that folder private and back it up: losing it means approving the app once more. Set `--identity` to another code-signing identity, or to `-` for an ad-hoc build. Xcode can open Package.swift. Use the packaging command to produce a standalone app with weights and runtime.

For a repeatable, silent capture-to-insertion check, set APP to the built app. This exercises the production audio graph using a muted player, pause/resume, both models, actual NSTextView editing, undo, recall, a private clipboard and persistent history.

```sh
APP="$PWD/dist/OpenSpeech.app"
"$APP/Contents/MacOS/OpenSpeech" --verify-workflow \
  "$APP/Contents/Resources" "$APP/Contents/Helpers/Inference/llama-server" \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/workflow.json"
```

The external-editor test exercises real system keyboard events and the production Accessibility delivery path. Quit the ordinary studio window’s app using the menu-bar **Quit OpenSpeech** command before this test so only the test process receives global keys. Approve the packaged app’s Accessibility access first.

```sh
swiftc Scripts/test-editor.swift -o "$PWD/.cache/OpenSpeechTestEditor"
open -n -W -a "$APP" --args --verify-desktop \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/.cache/OpenSpeechTestEditor" "$PWD/desktop.json"
```

Append `--web` after the desktop report path to exercise a real WebKit textarea. Both desktop variants close the studio and check the persistent widget, hands-free lock, pause/resume, automatic insertion, changing the selected field during processing, Paste Back into a second selected field and the timed clipboard preview.

To run the separate integration tests against two native fields, two WebKit fields, and the widget, grant Accessibility to the test runner and use the following command. The foreground tests require an uninterrupted desktop while they open and close their test editors.

```sh
OPENSPEECH_TEST_EDITOR="$PWD/.cache/OpenSpeechTestEditor" OPENSPEECH_TEST_APP="$APP" \
  swift test -c release --scratch-path "$PWD/.cache/build"
```

Set `OPENSPEECH_TEST_CHROME=1` to add the Chrome selection-and-undo check. Foreground changes can cause guarded undo to decline.

The optional physical-microphone check uses the normal running app, holds and releases the default recording chord while a dedicated editor is focused, and plays a short known phrase through the current output. It requires the speaker and microphone to be within acoustic range and leaves the resulting take in normal history. The system volume is untouched.

```sh
swift Scripts/live-check.swift "$PWD/.cache/OpenSpeechTestEditor" \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/acoustic.json"
```

## Reproduce the model comparison

The verification directory includes the text cases, human speech samples, references and raw results. Generate the five synthetic WAV fixtures on your own Mac with `python3 Scripts/fixtures.py "$PWD/Verification"`. To rerun every cleanup candidate, populate a benchmark resource folder and pass it to the release binary.

```sh
BENCH="$PWD/.cache/benchmark"
mkdir -p "$BENCH/Models" "$BENCH/Results"
cp Resources/Models.json Resources/DefaultModel.txt "$BENCH/"
python3 Scripts/assets.py "$BENCH/Models" speech 0.8B 2B 4B Utter
"$APP/Contents/MacOS/OpenSpeech" --benchmark "$BENCH" \
  "$APP/Contents/Helpers/Inference/llama-server" "$PWD/Verification" "$BENCH/Results"
python3 Scripts/assets.py "$BENCH" Cohere2 CohereNano
"$APP/Contents/MacOS/OpenSpeech" --compare-speech CohereNano "$BENCH/CohereNano" \
  "$PWD/Verification" "$BENCH/Results/cohere-nano.json"
"$APP/Contents/MacOS/OpenSpeech" --compare-speech Cohere2 "$BENCH/Cohere2" \
  "$PWD/Verification" "$BENCH/Results/cohere-2.json"
python3 Scripts/score.py "$BENCH/Results"
```

[Measured quality and latency](BENCHMARK.md) · [Repository and model research](RESEARCH.md) · [Component attribution](Licenses/ATTRIBUTION.md)


## License

OpenSpeech’s source is distributed under the MIT License. Models, runtime components and the LibriSpeech fixtures retain their upstream licenses. [MIT license](LICENSE) · [Third-party notices](Licenses/ATTRIBUTION.md)
