# Changelog

## 1.6.3

- Add a red cancel button to the recording, paused, and processing widget. Escape cancels an active dictation even when a custom cancel shortcut is configured.
- Keep the original dictation field through transient app activation changes and verify the saved field immediately before insertion.

## 1.6.2

- Restore Command-Q to quit Stilltype when its window is active.
- Detect disabled or invalid global keyboard listeners, clean them up, and reconnect when Accessibility is available.
- Release keyboard listeners when access is revoked or the app quits.
