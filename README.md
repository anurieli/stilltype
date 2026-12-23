# Stilltype

**Local dictation for Apple Silicon. Hold ⌥⌘, speak, and release to paste at your cursor.**

Stilltype is an open-source alternative to Wispr Flow. Parakeet listens, a small local model cleans up the words, and a quiet widget above the Dock shows when the microphone is live. Your recordings, dictionary, corrections and models stay on your Mac. Open the Swift project in your editor or use the AI coding assistant of your choice.

**Built fully local, for fully local.**

![The Stilltype widget with Record and Settings](Verification/Widget/hover.png)

## Get started

Download the arm64 app for macOS 15 or later from [GitHub Releases](https://github.com/anurieli/stilltype/releases). It includes Parakeet TDT 0.6B v3, the Utter 1.7B cleanup model and the Metal runtime. If you have the app bundle, move Stilltype.app to Applications and open it. To build from source, run the packaging command below. The first build downloads the pinned models and dependencies. Everyday dictation works offline.

Warm recognition and cleanup took about an eighth of a second at the median on the test Mac Studio M3 Ultra. The benchmark includes individual outputs, latency distributions and model comparisons. [Quality and latency](BENCHMARK.md)

## First dictation

1. Grant permissions to the installed copy in Applications. If a previous build already appears in Accessibility and the shortcut stays unavailable, add the installed Stilltype.app with the + button. Use **Dictation → Set up** or **Settings → General** to see the live status. Enable **Microphone** for recording and **Accessibility** for keyboard shortcuts and insertion. macOS 27 may display the Accessibility permission pane as **Device Control and Data Access**. If **Keyboard** remains disabled, use its Enable button for Input Monitoring and reopen the app if macOS requests it.
2. Wait for **On-device models ready**. Place the insertion point in a text field in another app.
3. Hold Option and Command together and speak. Release either modifier to transcribe, clean and insert at the captured caret. For hands-free recording, press Space while holding the two modifiers, or press Option–Command–Space together. Release the keys and keep speaking. Tap the recording chord again or click the widget’s checkmark to finish. Space pauses and resumes a locked take. Esc cancels during recording or processing.
4. A successful insertion shows **Pasted** for about one second, then the widget returns to idle. **Undo Last Paste** is available from the menu-bar icon for five seconds by default. **Paste Back** (Control–Command–V) inserts the most recent completed text at your current caret or replaces the current selection, including after you click a different field. That retrieval action uses your saved correction when one exists.

| Action | Default | Availability |
|---|---|---|
| Hold to speak | ⌥ ⌘ | Press together to record, release to insert |
| Lock hands-free | ⌥ ⌘ Space | From idle or during a hold |
| Finish locked recording | ⌥ ⌘ tap | Recording or paused |
| Pause or resume | Space | Recording or paused |
| Cancel | Esc | Recording, paused, transcribing, or cleaning |
| Paste Back | ⌃ ⌘ V | Idle |

**Settings → Shortcuts** records replacement chords and offers the earlier tap-to-toggle interaction. The default hold has a 65 ms arming interval to filter ordinary Option–Command shortcuts. Another key, an extra modifier or a pointer gesture cancels a pending hold. A later conflicting key cancels an unlatched recording and passes through. Repeats are consumed for active commands.

The dormant widget sits above the Dock across Spaces. During capture it expands into a live audio waveform with elapsed time. Hover over the dormant widget for Record and Settings. The gear opens Settings, which includes permissions and shortcuts. These controls retract when the pointer leaves. Clicking Record starts a hands-free take. Pause, Resume and Finish are available during a hands-free take. Click × or press Esc to cancel transcription or cleanup. Closing the studio window leaves the widget and global shortcuts running. Use **Settings → General → Show menu bar icon** to hide or restore the status item. The widget gear and reopening Stilltype from Applications both open the studio. Right-click the widget for Settings, Quit and an active Undo Last Paste action.

## Models and writing

**Settings → Models** switches the warm cleanup worker. The default is the Utter Qwen3-1.7B dictation fine-tune in Q6_K. The three Qwen3.5 Q4_K_M alternatives can be installed individually. All three were also installed on the build Mac. The app checks the pinned SHA-256 before publishing a downloaded model. Core ML handles speech and llama.cpp handles Metal cleanup. Only the chosen cleanup model is warmed by each app instance.

- **Verbatim** applies explicit English spoken commands and dictionary expansions and preserves the rest of the ASR text.
- **Light** removes disfluencies and makes minimal grammar, punctuation and spelling edits.
- **Polished** also improves sentence flow. The prompt instructs the model to preserve the original language, details, intent and register.

The command parser handles comma, period/full stop, question mark, exclamation mark, colon, semicolon, open/close parentheses, open/close quote, new line, new paragraph, bullet point and scratch that. The last command removes the preceding clause or sentence. Recognition may already have converted a spoken command to punctuation. The parser handles duplicated engine punctuation and common literal contexts such as “Oxford comma.” Say **quote hello quote** for `"hello"`. **End quote** and **unquote** also close a quotation. **The word quote** keeps the word. Say **new line** on its own for a single line break, or **one new line two** for two lines. **The word new line** keeps the words. Line breaks at either end, consecutive breaks, and the spellings “newline” and “new-line” are supported. Cleanup edits the text on each line and preserves the line separators. The app checks numbers, protected spellings, negation, formatting, questions and some language changes before accepting a rewrite. Ambiguous speech and model edits can still require correction.

**Dictionary** accepts spoken and written forms for names, companies, terms, abbreviations, spellings, phrases and expansions. Longer matching phrases take precedence. Replacements are applied in one pass. **Settings → Profiles** maps an app bundle ID to email, messaging, coding, notes or AI-prompt preferences. Use **Choose application…** to fill in a bundle ID.

## Insertion and undo

Stilltype retains the destination application, window, focused accessibility element, text and UTF-16 selection when recording starts. It rechecks the field immediately before making a targeted selected-text edit and verifies the result. Supported fields receive a single edit. Direct selected-text insertion leaves the clipboard untouched. For readable text controls that delegate edits to their Paste handler, Stilltype can post one process-targeted paste, verify the new value and restore the previous clipboard only while it still owns the temporary contents. It skips this path for concealed, unmaterializable or oversized clipboard contents.

When the original application, window, field, selection or content changes, or the editor cannot accept a verifiable edit, Stilltype preserves the transcript and opens a six-second preview above the Dock. The card shows the text, Copy, a dismiss button and a shrinking time bar. Clipboard fallback copies automatically when possible. A newer clipboard change during attempted delivery is preserved. A secure field also takes the clipboard path. Automatic insertion support depends on the target app’s macOS Accessibility implementation.

Undo targets the recorded field and inserted span. It checks the deadline, focus, expected full text and selection and restores replaced text where applicable. It never sends a global Command–Z. The countdown is adjustable from zero to 30 seconds.

## History and approved examples

**History** searches original and cleaned text, saved corrections, model and destination. Expand a record to inspect both versions, model, profile, mode, timings and duration. Give feedback, save a corrected version, then explicitly choose **Approve for export**. Editing a correction clears its approval.

**Export approved…** writes a UTF-8 JSONL file with one conversation per line. Each has system, user and assistant messages containing the editing prompt, original speech transcript and approved target. A thumbs-up alone does not approve a record. Approved corrections can become short style examples in later cleanup prompts. Two or more matching word/phrase corrections produce a dictionary suggestion for review. Training runs are separate from dictation. No model parameters change automatically.

Local files are under `~/Library/Application Support/Stilltype/`. Library.json stores history, settings, approval state and the dictionary. Models contains optional installed GGUFs. Temporary contains active takes. Completed, failed and cancelled takes are removed unless audio retention was enabled for a completed recording. The next launch clears interrupted temporary WAV files. Retained WAVs are accessible from History. Model downloads are the app’s outbound network operation. Inference calls use a filesystem Unix socket in a private directory.

## Feedback, storage and deletion

Open **Feedback** to save a private problem report or idea. Each note records the app version. Transcription-specific ratings, corrections and approval for training live in **History**.

**Settings → Storage** shows file sizes for recordings, the local library, diagnostics, temporary audio and models, with a combined total. Expand an entry in History to delete its audio while keeping the text and approval, or delete the dictation and its recording together. Storage also provides bulk deletion. Every deletion asks for confirmation. Files you exported elsewhere remain under your control.

The optional local diagnostics contain event times, matched actions, model identity, processing durations, permission state and delivery outcomes such as a missing field or changed target. They exclude transcript text, audio and clipboard contents. View recent events, reveal the JSONL files, switch logging off or clear the logs in Storage. The current and previous log files together are capped at approximately 1 MiB.

## Build and verify

The source uses Swift Package Manager with a pinned FluidAudio commit. This release was built on arm64 macOS 27.2.1 with Swift 6.4.4 and Apple Command Line Tools. Minimum deployment target is macOS 15. The app is locally ad-hoc signed. The delivered copy has not been Developer ID signed or notarized.

From this source directory, use a cache and output path you own. The first build needs network access for pinned source, runtime and model files.

```sh
python3 Scripts/build-app.py --cache "$PWD/.cache" --output "$PWD/dist/Stilltype.app"
python3 Scripts/fixtures.py "$PWD/Verification"
swift test -c release --scratch-path "$PWD/.cache/build"
```

The builder verifies the runtime archive and model files, collects the required dylibs, compiles the worker supervisor, generates the icon, and signs and verifies the app. Set `--identity` to an available code-signing identity for a separately signed build. Xcode can open Package.swift. Use the packaging command to produce a standalone app with weights and runtime.

For a repeatable, silent capture-to-insertion check, set APP to the built app. This exercises the production audio graph using a muted player, pause/resume, both models, actual NSTextView editing, undo, recall, a private clipboard and persistent history.

```sh
APP="$PWD/dist/Stilltype.app"
"$APP/Contents/MacOS/Stilltype" --verify-workflow \
  "$APP/Contents/Resources" "$APP/Contents/Helpers/Inference/llama-server" \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/workflow.json"
```

The external-editor test exercises real system keyboard events and the production Accessibility delivery path. Quit the ordinary studio window’s app using the menu-bar **Quit Stilltype** command before this test so only the test process receives global keys. Approve the packaged app’s Accessibility access first.

```sh
swiftc Scripts/test-editor.swift -o "$PWD/.cache/StilltypeTestEditor"
open -n -W -a "$APP" --args --verify-desktop \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/.cache/StilltypeTestEditor" "$PWD/desktop.json"
```

Append `--web` after the desktop report path to exercise a real WebKit textarea. Both desktop variants close the studio and check the persistent widget, hands-free lock, pause/resume, automatic insertion, Paste Back into a second selected field and the timed clipboard preview.

To run the separate integration tests against two native fields, two WebKit fields, and the widget, grant Accessibility to the test runner and use the following command. The foreground tests require an uninterrupted desktop while they open and close their test editors.

```sh
STILLTYPE_TEST_EDITOR="$PWD/.cache/StilltypeTestEditor" STILLTYPE_TEST_APP="$APP" \
  swift test -c release --scratch-path "$PWD/.cache/build"
```

Set `STILLTYPE_TEST_CHROME=1` to add the Chrome selection-and-undo check. Foreground changes can cause guarded undo to decline.

The optional physical-microphone check uses the normal running app, holds and releases the default recording chord while a dedicated editor is focused, and plays a short known phrase through the current output. It requires the speaker and microphone to be within acoustic range and leaves the resulting take in normal history. The system volume is untouched.

```sh
swift Scripts/live-check.swift "$PWD/.cache/StilltypeTestEditor" \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/acoustic.json"
```

## Reproduce the model comparison

The verification directory includes the text cases, human speech samples, references and raw results. Generate the five synthetic WAV fixtures on your own Mac with `python3 Scripts/fixtures.py "$PWD/Verification"`. To rerun every cleanup candidate, populate a benchmark resource folder and pass it to the release binary.

```sh
BENCH="$PWD/.cache/benchmark"
mkdir -p "$BENCH/Models" "$BENCH/Results"
cp Resources/Models.json Resources/DefaultModel.txt "$BENCH/"
python3 Scripts/assets.py "$BENCH/Models" speech 0.8B 2B 4B Utter
"$APP/Contents/MacOS/Stilltype" --benchmark "$BENCH" \
  "$APP/Contents/Helpers/Inference/llama-server" "$PWD/Verification" "$BENCH/Results"
python3 Scripts/assets.py "$BENCH" Cohere2 CohereNano
"$APP/Contents/MacOS/Stilltype" --compare-speech CohereNano "$BENCH/CohereNano" \
  "$PWD/Verification" "$BENCH/Results/cohere-nano.json"
"$APP/Contents/MacOS/Stilltype" --compare-speech Cohere2 "$BENCH/Cohere2" \
  "$PWD/Verification" "$BENCH/Results/cohere-2.json"
python3 Scripts/score.py "$BENCH/Results"
```

[Measured quality and latency](BENCHMARK.md) · [Repository and model research](RESEARCH.md) · [Component attribution](Licenses/ATTRIBUTION.md)


## License

Stilltype’s source is distributed under the MIT License. Models, runtime components and the LibriSpeech fixtures retain their upstream licenses. [MIT license](LICENSE) · [Third-party notices](Licenses/ATTRIBUTION.md)
