import AVFoundation
import AppKit
import DictationCore
import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

private let paper = Color(red: 0.966, green: 0.961, blue: 0.937)
private let ink = Color(red: 0.105, green: 0.157, blue: 0.147)
private let fern = Color(red: 0.15, green: 0.34, blue: 0.275)
private let muted = Color(red: 0.33, green: 0.38, blue: 0.35)
private let rule = Color.black.opacity(0.11)
private let mint = Color(red: 0.75, green: 0.88, blue: 0.71)
private func timeText(_ seconds: Double) -> String {
  String(format: "%d:%02d", Int(max(0, seconds)) / 60, Int(max(0, seconds)) % 60)
}
private func title(_ s: String, _ size: CGFloat = 34) -> some View {
  Text(s).font(.system(size: size, weight: .regular, design: .serif)).foregroundStyle(ink)
}
private func label(_ s: String) -> some View {
  Text(s.uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(
    1.15
  ).foregroundStyle(muted)
}
private struct Keycap: View {
  let name: String
  var body: some View {
    Text(name).font(.system(size: 12, weight: .medium)).padding(.horizontal, 8).padding(
      .vertical, 4
    ).background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 5)).overlay(
      RoundedRectangle(cornerRadius: 5).stroke(rule))
  }
}
private struct Plate<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 14) { content }.padding(18).frame(
      maxWidth: .infinity, alignment: .leading
    ).background(Color.white.opacity(0.48), in: RoundedRectangle(cornerRadius: 12)).overlay(
      RoundedRectangle(cornerRadius: 12).stroke(rule))
  }
}
struct BrandMark: View {
  var body: some View {
    HStack(alignment: .center, spacing: 2.5) {
      ForEach(Array([9, 18, 26, 16, 9].enumerated()), id: \.offset) { _, h in
        Capsule().fill(mint).frame(width: 3, height: CGFloat(h))
      }
    }.frame(width: 38, height: 38).background(fern, in: RoundedRectangle(cornerRadius: 11))
  }
}
struct StudioView: View {
  @ObservedObject var s: Studio
  @ViewState private var selectedEntry: UUID?
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 9) {
          BrandMark()
          Text("OpenSpeech").font(.system(size: 24, weight: .medium, design: .serif))
        }.padding(.bottom, 38)
        ForEach(Page.allCases, id: \.self) { page in
          Button {
            s.stopLearning()
            s.page = page
          } label: {
            HStack(spacing: 12) {
              Image(systemName: page.icon).frame(width: 18)
              Text(page.rawValue)
              Spacer()
            }.padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
          }.buttonStyle(.plain).foregroundStyle(s.page == page ? mint : Color.white.opacity(0.8))
            .background(
              s.page == page ? Color.white.opacity(0.09) : .clear,
              in: RoundedRectangle(cornerRadius: 9))
        }
        Spacer()
        HStack(spacing: 7) {
          Circle().fill(s.ready ? mint : .orange).frame(width: 7, height: 7)
          Text(
            s.warming
              ? "Warming models" : s.ready ? "On-device models ready" : "Models need attention"
          ).font(.caption)
        }
      }.foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 25).frame(width: 197)
        .background(ink)
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          title(s.page.rawValue)
          Spacer()
          if s.page == .history {
            Button("Export approved…") { export() }.disabled(
              !s.library.entries.contains(where: \.approved))
          }
        }.padding(.horizontal, 30).padding(.top, 24).padding(.bottom, 18)
        Divider()
        if !s.message.isEmpty {
          HStack {
            Image(systemName: "info.circle")
            Text(s.message).font(.callout).textSelection(.enabled)
            Spacer()
            Button {
              s.message = ""
            } label: {
              Image(systemName: "xmark")
            }.buttonStyle(.plain)
          }.padding(12).background(Color.orange.opacity(0.10))
        }
        switch s.page {
        case .desk:
          Desk(
            s: s,
            select: { id in
              selectedEntry = id
              s.page = .history
            })
        case .history: History(s: s, selected: $selectedEntry)
        case .dictionary: Vocabulary(s: s)
        case .settings: Options(s: s)
        case .feedback: FeedbackPage(s: s)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(paper)
    }.foregroundStyle(ink).tint(fern).preferredColorScheme(.light).frame(
      minWidth: 790, minHeight: 545)
  }
  private func export() {
    let p = NSSavePanel()
    p.nameFieldStringValue = "OpenSpeech-approved.jsonl"
    if p.runModal() == .OK, let url = p.url {
      do { try Training.jsonl(s.library.entries).write(to: url, options: .atomic) } catch {
        s.message = error.localizedDescription
      }
    }
  }
}
private struct DeskWave: View {
  @ObservedObject var meter: LevelMeter
  let active: Bool
  var body: some View {
    let levels = meter.levels
    Canvas { c, sz in
      for n in 0..<30 {
        let x = Double(n) / 29
        let envelope = sin(x * .pi)
        let h =
          3
          + (active ? levels[n % levels.count] : abs(sin(x * 13) + 0.5 * cos(x * 37)) / 1.5)
          * envelope * (sz.height - 4)
        c.fill(
          Path(
            roundedRect: CGRect(
              x: x * (sz.width - 3), y: (sz.height - h) / 2, width: 3, height: h),
            cornerRadius: 1.5), with: .color(mint.opacity(0.9)))
      }
    }.frame(width: 104, height: 47).accessibilityHidden(true)
  }
}
private struct Desk: View {
  @ObservedObject var s: Studio
  var select: (UUID) -> Void
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        VStack(alignment: .leading, spacing: 16) {
          HStack {
            Image(systemName: "waveform")
            Text("MICROPHONE").font(.system(size: 10, weight: .semibold, design: .monospaced))
              .tracking(1.4)
            Spacer()
            Text(timeText(Double(s.elapsedSeconds))).monospacedDigit()
          }.foregroundStyle(mint)
          HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
              Text(
                s.phase == .idle
                  ? (s.warming
                    ? "Warming up" : !s.mic || !s.keysReady ? "Finish setup" : "Ready to dictate")
                  : s.cancelling ? "Cancelling" : s.phase.rawValue.capitalized
              ).font(.system(size: 34, weight: .regular, design: .serif))
              Text(
                s.keys.usesHold
                  ? "Hold \(s.keys.bindings[.toggle]?.label ?? "⌥⌘") to speak. Release to insert."
                  : "Tap \(s.keys.bindings[.toggle]?.label ?? "⌥⌘") to start or finish."
              ).foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
            DeskWave(meter: s.meter, active: s.phase == .recording && !s.cancelling)
          }
          Divider().overlay(.white.opacity(0.2))
          HStack {
            if s.cancelling {
              Button("Keep this recording") { s.keep() }.buttonStyle(.borderedProminent)
                .tint(mint).foregroundStyle(ink)
              Button("Discard now") { s.discard() }.buttonStyle(.bordered)
            } else {
              Button {
                s.act(.toggle)
              } label: {
                Label(
                  s.phase == .idle ? "Record here" : "Finish",
                  systemImage: s.phase == .idle ? "mic.fill" : "stop.fill")
              }.disabled(!s.ready || [.transcribing, .cleaning].contains(s.phase)).buttonStyle(
                .borderedProminent
              ).tint(mint).foregroundStyle(ink)
              if s.phase == .recording || s.phase == .paused {
                Button(s.phase == .paused ? "Resume" : "Pause") { s.act(.pause) }.buttonStyle(
                  .bordered)
              }
              if s.phase != .idle { Button("Cancel") { s.act(.cancel) }.buttonStyle(.bordered) }
            }
            Spacer()
            Text(s.receipt.isEmpty ? "Parakeet v3" : s.receipt).font(.caption.monospaced())
          }
        }.padding(22).foregroundStyle(.white).background(
          fern, in: RoundedRectangle(cornerRadius: 15))
        if !s.mic || !s.keysReady {
          Plate {
            HStack {
              Image(systemName: "switch.2")
              Text("Finish microphone and shortcut setup").fontWeight(.medium)
              Spacer()
              Button("Set up") { s.page = .settings }
            }
          }
        }
        HStack {
          title("Recent dictations", 22)
          Spacer()
          Button("View history") { s.page = .history }.buttonStyle(.link)
        }
        if s.library.entries.isEmpty {
          Plate {
            Label("Your first dictation will appear here.", systemImage: "text.alignleft")
              .foregroundStyle(muted)
            Text("Review the original, save a correction, or approve an example for training.")
              .font(.callout).foregroundStyle(muted)
          }
        } else {
          ForEach(s.library.entries.prefix(4)) { entry in
            Button {
              select(entry.id)
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 5) {
                  Text(entry.correction ?? entry.clean).lineLimit(2)
                  Text(entry.date.formatted()).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(muted)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Divider()
          }
        }
        if !s.notice.isEmpty { Text(s.notice).font(.caption).foregroundStyle(muted) }
      }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
private struct History: View {
  @ObservedObject var s: Studio
  @Binding var selected: UUID?
  @ViewState var search = ""
  var filtered: [Entry] {
    s.library.entries.filter { e in
      search.isEmpty
        || [e.raw, e.clean, e.correction ?? "", e.application, e.model].contains {
          $0.localizedCaseInsensitiveContains(search)
        }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      TextField("Search transcriptions", text: $search).textFieldStyle(.roundedBorder)
      if filtered.isEmpty {
        Text(
          search.isEmpty
            ? "Finished dictations are saved here on this Mac." : "No matching transcriptions."
        ).foregroundStyle(muted)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(filtered) { e in
            Plate {
              Button {
                selected = selected == e.id ? nil : e.id
              } label: {
                HStack {
                  VStack(alignment: .leading, spacing: 7) {
                    Text(
                      e.date.formatted() + "   ·   "
                        + (e.application.isEmpty ? "Dictation" : e.application)
                    ).font(.caption).foregroundStyle(muted)
                    Text(e.correction ?? e.clean).lineLimit(selected == e.id ? nil : 2)
                      .multilineTextAlignment(.leading)
                  }
                  Spacer()
                  Image(systemName: selected == e.id ? "chevron.up" : "chevron.down")
                }.contentShape(Rectangle())
              }.buttonStyle(.plain)
              if selected == e.id { EntryDetail(s: s, entry: e).id(e.id) }
            }
          }
        }
      }
    }.padding(24)
  }
}
private struct EntryDetail: View {
  @ObservedObject var s: Studio
  let entry: Entry
  @ViewState var draft: String
  @ViewState private var removal: DataRemoval?
  init(s: Studio, entry: Entry) {
    self.s = s
    self.entry = entry
    _draft = ViewState(initialValue: entry.correction ?? entry.clean)
  }
  func edit(_ f: (inout Entry) -> Void) {
    if let i = s.library.entries.firstIndex(where: { $0.id == entry.id }) {
      f(&s.library.entries[i])
      s.save()
    }
  }
  var body: some View {
    Divider()
    label("Raw transcript")
    Text(entry.raw).textSelection(.enabled)
    label("Original cleanup")
    Text(entry.clean).textSelection(.enabled)
    label("Correction")
    TextEditor(text: $draft).font(.body).frame(minHeight: 62).padding(5).overlay(
      RoundedRectangle(cornerRadius: 5).stroke(rule))
    HStack {
      Button("Save correction") {
        edit {
          $0.correction = draft
          $0.approved = false
        }
      }.disabled(
        draft.trimmingCharacters(in: .whitespaces).isEmpty
          || draft == (entry.correction ?? entry.clean))
      ForEach([1, -1], id: \.self) { rating in
        Button {
          edit { $0.rating = $0.rating == rating ? 0 : rating }
        } label: {
          Image(
            systemName: (rating == 1 ? "hand.thumbsup" : "hand.thumbsdown")
              + (entry.rating == rating ? ".fill" : ""))
        }.help(rating == 1 ? "Thumbs up" : "Thumbs down")
      }
      Spacer()
      Toggle(
        "Approve for export",
        isOn: Binding(get: { entry.approved }, set: { value in edit { $0.approved = value } })
      ).toggleStyle(.checkbox).disabled(draft != (entry.correction ?? entry.clean))
    }
    Text(
      "\(entry.speech) · \(entry.model)\n\(entry.mode.rawValue) · \(entry.profile.rawValue) · \(entry.dictionary.count) dictionary entries\nAudio \(timeText(entry.seconds))   Recognition \(entry.asrSeconds, specifier:"%.2f")s   Cleanup \(entry.cleanSeconds,specifier:"%.2f")s"
    ).font(.caption).foregroundStyle(muted)
    HStack {
      if let audio = entry.audioFile, let url = s.recordingURL(audio) {
        Button("Reveal audio") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Button("Delete audio…") { removal = .audio(entry.id) }
      }
      Spacer()
      Button("Delete dictation…", role: .destructive) { removal = .entry(entry.id) }
    }.disabled(!s.canChangeData).dataRemovalAlert($removal, studio: s)
  }
}
private struct Vocabulary: View {
  @ObservedObject var s: Studio
  @ViewState var spoken = ""
  @ViewState var written = ""
  @ViewState var category = "Name"
  @ViewState var editID: UUID?
  let kinds = [
    "Name", "Company", "Technical term", "Abbreviation", "Spelling", "Phrase", "Expansion",
  ]
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Plate {
          title(editID == nil ? "Add an entry" : "Edit entry", 22)
          HStack {
            TextField("Spoken form", text: $spoken)
            Image(systemName: "arrow.right")
            TextField("Written form or expansion", text: $written)
          }.textFieldStyle(.roundedBorder)
          HStack {
            Picker("Type", selection: $category) { ForEach(kinds, id: \.self) { Text($0) } }
              .fixedSize()
            Spacer()
            if editID != nil { Button("Cancel") { reset() } }
            Button(editID == nil ? "Add entry" : "Save") { save() }.buttonStyle(.borderedProminent)
              .disabled(
                spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  || written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
        let suggestions = Training.suggestions(s.library.entries).filter { t in
          !s.library.terms.contains { $0.spoken.caseInsensitiveCompare(t.spoken) == .orderedSame }
        }
        if !suggestions.isEmpty {
          label("From recurring corrections")
          ForEach(suggestions) { t in
            HStack {
              Text(t.spoken + " → " + t.written)
              Spacer()
              Button("Accept") {
                s.library.terms.append(t)
                s.save()
              }
            }
          }
        }
        label("Personal dictionary · \(s.library.terms.count)")
        ForEach(s.library.terms) { t in
          HStack {
            VStack(alignment: .leading) {
              Text(t.written).fontWeight(.medium)
              Text(t.spoken + "   ·   " + t.category).font(.caption).foregroundStyle(muted)
            }
            Spacer()
            Button("Edit") {
              spoken = t.spoken
              written = t.written
              category = t.category
              editID = t.id
            }
            Button {
              s.library.terms.removeAll { $0.id == t.id }
              s.save()
            } label: {
              Image(systemName: "trash")
            }.help("Remove dictionary entry")
          }
          Divider()
        }
      }.padding(24)
    }
  }
  func reset() {
    editID = nil
    spoken = ""
    written = ""
  }
  func save() {
    let a = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
    let b = written.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.library.terms.contains(where: {
      $0.id != editID && $0.spoken.caseInsensitiveCompare(a) == .orderedSame
    }) {
      s.message = "That spoken form already has an entry."
      return
    }
    var term = Term(a, b, category)
    if let id = editID, let i = s.library.terms.firstIndex(where: { $0.id == id }) {
      term.id = id
      s.library.terms[i] = term
    } else {
      s.library.terms.append(term)
    }
    reset()
    s.save()
  }
}
