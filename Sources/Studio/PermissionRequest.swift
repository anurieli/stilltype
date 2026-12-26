import Foundation

/// What an Enable button has to do for one permission.
///
/// macOS ties an approval to the app's code signature. After an update whose
/// signature changed, System Settings still shows the old approval as on, but it
/// no longer applies and asking again does nothing. Clearing it first makes the
/// request work.
struct PermissionRequest: Equatable {
  let anchor: String
  let reset: [String]

  init(_ kind: String, access: Bool) {
    switch kind {
    case "Microphone":
      anchor = "Microphone"
      reset = []
    case "Keyboard" where access:
      anchor = "ListenEvent"
      reset = ["ListenEvent"]
    default:
      // The shortcut listener needs Accessibility, so Keyboard starts here too.
      anchor = "Accessibility"
      reset = access ? [] : ["Accessibility", "ListenEvent"]
    }
  }

  /// Removes this app's own approvals. Other apps are never touched.
  func clearStaleApprovals(bundle: String? = Bundle.main.bundleIdentifier) {
    guard let bundle else { return }
    for service in reset {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
      process.arguments = ["reset", service, bundle]
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      guard (try? process.run()) != nil else { continue }
      process.waitUntilExit()
    }
  }
}
