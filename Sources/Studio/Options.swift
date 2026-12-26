import AppKit
import DictationCore
import SwiftUI

struct Options: View {
  @ObservedObject var s: Studio
  @ViewState var section = "General"
  @ViewState var appID = ""
  @ViewState var profile = Profile.email
  let sections = ["General", "Models", "Shortcuts", "Profiles", "Storage"]
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Picker("Settings section", selection: $section) { ForEach(sections, id: \.self) { Text($0) } }
        .pickerStyle(.segmented).labelsHidden().onChange(of: section) { _, _ in s.stopLearning() }
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          switch section {
          case "Storage": StoragePanel(s: s)
          case "General":
            heading("Permissions")
            permission("Microphone", s.mic, "Capture audio from the selected system input.")
            permission("Accessibility", s.access, "Insert text at the active cursor and undo in that field.")
            permission(
              "Keyboard", s.keysReady,
              s.access
                ? "Use your shortcuts while another app is active."
                : "Turns on with Accessibility.")
            Divider()
            Toggle("Show menu bar icon", isOn: Binding(get: { s.showsMenuIcon }, set: {
              s.library.preferences.showMenuBarIcon = $0
              s.save()
            }))
            heading("Dictation")
            Picker(
              "Cleanup",
              selection: Binding(
                get: { s.library.preferences.mode },
                set: {
                  s.library.preferences.mode = $0
                  s.save()
                  s.warm()
                })
            ) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
              .disabled(s.phase != .idle || s.warming)
            Text(
              "Verbatim applies spoken commands and dictionary entries. Light removes disfluencies. Polished also edits grammar and flow."
            ).font(.callout).foregroundStyle(.secondary)
            Stepper(
              "Undo window   \(s.library.preferences.undoSeconds)s",
              value: Binding(
                get: { s.library.preferences.undoSeconds },
                set: {
                  s.library.preferences.undoSeconds = $0
                  s.save()
                }), in: 0...30)
            Toggle(
              "Retain audio with completed dictations",
              isOn: Binding(
                get: { s.library.preferences.keepAudio },
                set: {
                  s.library.preferences.keepAudio = $0
                  s.save()
                }))
          case "Models":
            heading("Speech recognition")
            row("Parakeet TDT 0.6B v3", "Core ML · Neural Engine · 25 languages") {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            Divider()
            heading("Cleanup model")
            ForEach(s.models) { m in
              let present = Files.model(m, resources: s.resources) != nil
              row(
                m.name,
                "\(m.size) · "
                  + (m.name.hasPrefix("Utter")
                    ? "Dictation fine-tune · Q6_K"
                    : m.name.hasPrefix("Gemma") ? "Best for Transform · QAT Q4" : "Metal · Q4_K_M")
              ) {
                if s.selected == m {
                  Label("Selected", systemImage: "checkmark.circle.fill").font(.caption)
                } else if present {
                  Button("Select") {
                    s.library.preferences.model = m.id
                    s.save()
                    s.warm()
                  }.disabled(s.phase != .idle || s.warming)
                } else {
                  Button(s.installing == m.id ? "Downloading…" : "Download") { s.install(m) }
                    .disabled(s.installing != nil)
                }
              }
              Divider()
            }
            if !s.ready && !s.warming { Button("Retry model preparation") { s.warm() } }
          case "Shortcuts":
            heading("Keyboard shortcuts")
            Picker(
              "Activation",
              selection: Binding(
                get: { s.keys.usesHold },
                set: { v in
                  s.keys.endLearn()
                  s.keys.usesHold = v
                  s.library.preferences.holdToTalk = v
                  s.save()
                })
            ) {
              Text("Hold to talk").tag(true)
              Text("Tap to toggle").tag(false)
            }.disabled(s.phase != .idle)
            Text(
              s.keys.usesHold
                ? "Hold to record. Release to insert. Use the lock shortcut while holding for hands-free dictation, then tap the recording chord to finish."
                : "Tap and release the recording chord to start or finish."
            ).font(.callout).foregroundStyle(.secondary)
            ForEach(Action.allCases, id: \.self) { action in
              row(
                [
                  .toggle: "Record / finish", .lock: "Lock hands-free", .pause: "Pause / resume",
                  .cancel: "Cancel",
                  .recall: "Paste Back",
                ][action]!,
                [
                  .toggle: "Available across apps", .lock: "During a hold or from idle",
                  .pause: "Use the widget, or assign a shortcut with a modifier",
                  .cancel: "During recording or processing (Esc always works)",
                  .recall: "Insert the last transcript at the current caret",
                ][action]!
              ) {
                Button(
                  s.learning == action
                    ? "Press shortcut…" : s.keys.bindings[action]?.label ?? "Assign"
                ) { if s.learning == action { s.stopLearning() } else { s.learn(action) } }
              }
              Divider()
            }
            Button("Restore default shortcuts") {
              s.stopLearning()
              s.keys.bindings = BindingKey.defaults
              s.library.preferences.bindings = BindingKey.defaults
              s.save()
            }
          default:
            heading("Application profiles")
            Toggle(
              "Apply formatting by destination app",
              isOn: Binding(
                get: { s.library.preferences.useProfiles },
                set: {
                  s.library.preferences.useProfiles = $0
                  s.save()
                }))
            HStack {
              TextField("Application bundle ID", text: $appID)
              Picker("Style", selection: $profile) {
                ForEach(Profile.allCases, id: \.self) { Text($0.rawValue) }
              }.labelsHidden()
              Button("Save") {
                s.library.preferences.profiles[
                  appID.trimmingCharacters(in: .whitespacesAndNewlines)] = profile
                s.save()
                appID = ""
              }.disabled(!appID.contains("."))
            }
            Button("Choose application…") {
              let p = NSOpenPanel()
              p.allowedContentTypes = [.applicationBundle]
              p.directoryURL = URL(fileURLWithPath: "/Applications")
              if p.runModal() == .OK, let url = p.url, let id = Bundle(url: url)?.bundleIdentifier {
                appID = id
              }
            }
            ForEach(s.library.preferences.profiles.keys.sorted(), id: \.self) { key in
              row(key, s.library.preferences.profiles[key]?.rawValue ?? "") {
                Button {
                  s.library.preferences.profiles.removeValue(forKey: key)
                  s.save()
                } label: {
                  Image(systemName: "minus.circle")
                }
              }
              Divider()
            }
          }
        }.padding(2).frame(maxWidth: .infinity, alignment: .leading)
      }
    }.padding(24).onDisappear { s.stopLearning() }
  }
  func heading(_ text: String) -> some View { Text(text).font(.system(size: 22, design: .serif)) }
  func permission(_ name: String, _ enabled: Bool, _ reason: String) -> some View {
    row(name, reason) {
      if enabled {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(
          "Enabled")
      } else {
        Button("Enable") { s.permissions(name) }
      }
    }
  }
  func row<T: View>(_ text: String, _ detail: String, @ViewBuilder trailing: () -> T) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(text).fontWeight(.medium)
        Text(detail).font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      trailing()
    }
  }
}
