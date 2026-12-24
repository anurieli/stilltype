import AppKit
import SwiftUI

extension View {
  func dataRemovalAlert(_ pending: Binding<DataRemoval?>, studio: Studio) -> some View {
    alert(pending.wrappedValue?.title ?? "Delete?", isPresented: Binding(
      get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
      presenting: pending.wrappedValue) { choice in
        Button("Cancel", role: .cancel) {}
        Button("Delete", role: .destructive) { studio.remove(choice) }
      } message: { choice in Text(choice.detail) }
  }
}

struct StoragePanel: View {
  @ObservedObject var s: Studio
  @ViewState private var usage = StorageUsage()
  @ViewState private var events = [DiagnosticLine]()
  @ViewState private var removal: DataRemoval?
  @ViewState private var refresh = 0
  private func size(_ bytes: Int) -> String {
    bytes == 0 ? "0 bytes" : ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }
  private func line(_ name: String, _ bytes: Int) -> some View {
    HStack { Text(name); Spacer(); Text(size(bytes)).monospacedDigit() }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Text("Local storage").font(.title2)
        Spacer()
        Button { refresh += 1 } label: { Image(systemName: "arrow.clockwise") }.help("Refresh storage and logs")
      }
      line("Retained audio", usage.recordings)
      line("History, dictionary, settings and feedback", usage.library)
      line("Diagnostic logs", usage.logs)
      line("Temporary audio", usage.temporary)
      line("Installed and bundled models", usage.models)
      Divider()
      line("Total file size", usage.total).fontWeight(.semibold)
      Text("\(s.library.entries.count) dictations · \(s.library.entries.filter(\.approved).count) approved training examples")
        .font(.caption).foregroundStyle(.secondary)
      HStack {
        Button("Delete all retained audio…") { removal = .allAudio }.disabled(usage.recordings == 0 || !s.canChangeData)
        Button("Delete all dictations…", role: .destructive) { removal = .allEntries }
          .disabled((s.library.entries.isEmpty && usage.recordings == 0) || !s.canChangeData)
      }
      Divider().padding(.vertical, 5)
      Text("Diagnostics").font(.title2)
      Toggle("Keep local diagnostic logs", isOn: Binding(
        get: { s.library.preferences.diagnosticLogging ?? true },
        set: { s.library.preferences.diagnosticLogging = $0; s.save() }))
      Text("Records timing, model, permissions, errors and paste outcomes. Dictated words, clipboard contents and audio are excluded. Logs rotate at 512 KiB, with one previous file.")
        .font(.callout).foregroundStyle(.secondary)
      HStack {
        Button("Show log files") { NSWorkspace.shared.open(s.diagnostics.directory) }.disabled(usage.logs == 0)
        Button("Clear logs…") { removal = .logs }.disabled(usage.logs == 0)
      }
      if !events.isEmpty {
        DisclosureGroup("Recent events") {
          ForEach(Array(events.enumerated()), id: \.offset) { _, event in
            HStack(alignment: .top) {
              Text(event.time.formatted(date: .omitted, time: .standard)).foregroundStyle(.secondary)
              Text(event.event.rawValue)
              Spacer()
              Text([event.outcome, event.milliseconds.map { "\($0) ms" }].compactMap { $0 }.joined(separator: " · "))
            }.font(.caption.monospaced())
          }
        }
      }
    }.dataRemovalAlert($removal, studio: s)
      .task(id: [refresh, s.dataRevision]) {
        let root = s.root, resources = s.resources, diagnostics = s.diagnostics
        let result = await Task.detached(priority: .utility) {
          (StorageUsage.measure(root: root, resources: resources), diagnostics.recent())
        }.value
        guard !Task.isCancelled else { return }
        usage = result.0
        events = result.1
      }
  }
}

struct FeedbackPage: View {
  @ObservedObject var s: Studio
  @ViewState private var draft = ""
  @ViewState private var category = "Idea"
  @ViewState private var removal: DataRemoval?
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text("Leave a note about OpenSpeech. Feedback is saved on this Mac.")
        Picker("Category", selection: $category) {
          ForEach(["Idea", "Problem", "Other"], id: \.self) { Text($0) }
        }.pickerStyle(.segmented).frame(maxWidth: 340)
        TextEditor(text: $draft).font(.body).padding(7).frame(minHeight: 90)
          .background(.background, in: RoundedRectangle(cornerRadius: 7))
          .overlay(RoundedRectangle(cornerRadius: 7).stroke(.secondary.opacity(0.25)))
          .accessibilityLabel("Feedback note")
        HStack {
          Button("Save feedback") { if s.note(draft, category: category) { draft = "" } }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 4000)
          if draft.count > 3500 { Text("\(draft.count) / 4000").font(.caption).foregroundStyle(.secondary) }
        }
        ForEach(s.library.feedback ?? []) { note in
          Divider()
          HStack {
            Text(note.category).fontWeight(.medium)
            Text(note.date.formatted()).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button { removal = .note(note.id) } label: { Image(systemName: "trash") }.help("Delete feedback")
          }
          Text(note.text).textSelection(.enabled)
        }
      }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
    }.dataRemovalAlert($removal, studio: s)
  }
}
