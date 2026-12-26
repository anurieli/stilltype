# Changelog

## 1.7.1

- Keep shortcuts working after an update. Builds are now signed with one stable local identity, so macOS keeps the Accessibility and Microphone approvals. Moving to this version from an earlier one needs approval one last time.
- Make Enable work when System Settings already shows OpenSpeech as on. The app clears its own outdated approval before asking again.
- Send Keyboard to Accessibility when that is the missing permission, instead of an Input Monitoring list without OpenSpeech in it.

## 1.7.0

- Add **Transform** to the hands-free recording widget. It stops the take, opens a small box for what to do with it ("make this an email", "bullet points", "translate to Hebrew"), and Return inserts the result. Return on an empty box inserts the take as usual.
- Add the Reshape AI node, which runs on a local model with no network access. It uses Gemma 4 E4B when downloaded (Settings, 4.2 GB), otherwise Qwen3.5 4B or 2B. The model loads only while a take is being transformed.

## 1.6.10

- Use far less CPU while recording: about 3% of one core instead of about 117% in our release-build test on an M3 Ultra. The widget waveform looks the same but no longer redraws the whole app.
- Redraw less while idle.
- Average the CPU meter over a full minute from the start, so loading the models at launch does not show red.

## 1.6.9

- Keep recording when a Bluetooth microphone changes mode or another audio device disconnects. The app reconnects to the current microphone and continues the same take.
- Press the dictation shortcut during the Cancelling countdown to finish and insert the take.

## 1.6.8

- Show memory and CPU meters at the bottom of the menu bar menu. They cover OpenSpeech and its cleanup model, and turn orange and then red when usage passes set limits.

## 1.6.7

- Keep Space to lock, Escape and Paste Back working while another app has Secure Input on, such as a password prompt left open in Terminal.
- Show a five-second Cancelling countdown with a Keep this recording button before a take is discarded. It covers the red ×, Escape, microphone interruptions and failed transcriptions. Takes under two seconds are still discarded at once.

## 1.6.6

- Insert at the focused field and cursor when transcription and cleanup finish, including after moving the cursor, changing pages or switching apps during dictation.
- Retry briefly when a focused editor is temporarily unavailable, and use native Paste for editable controls that cannot report a usable accessibility selection.
- Keep Undo bound to the field that actually received the transcript.

## 1.6.5

- Let Space, Return and other ordinary typing keys pass through while recording, paused or processing. Escape remains the sole unmodified control key; Pause and Resume use the widget by default. Remove older unmodified shortcuts on upgrade.
- Insert at the updated caret in the original focused editor after typing during dictation. Undo preserves the manually typed text.

## 1.6.4

- Use native Paste in Terminal and web-style editors whose accessibility values change or are unavailable. Keep delivery bound to the original focused application, window and editor.
- Report when Paste has been sent but the editor cannot confirm its result. Keep the transcript available on the clipboard in that case.

## 1.6.3

- Add a red cancel button to the recording, paused, and processing widget. Escape cancels an active dictation even when a custom cancel shortcut is configured.
- Keep the original dictation field through transient app activation changes and verify the saved field immediately before insertion.

## 1.6.2

- Restore Command-Q to quit OpenSpeech when its window is active.
- Detect disabled or invalid global keyboard listeners, clean them up, and reconnect when Accessibility is available.
- Release keyboard listeners when access is revoked or the app quits.
