import AppKit
import Foundation
import Testing

@testable import DictationCore

struct HotkeyTests {
  func run(
    _ events: [KeyEvent], phase: Phase = .idle, step: Double = 0.04,
    bindings: [Action: BindingKey] = BindingKey.defaults
  ) -> [(Action?, Bool)] {
    var r = ShortcutRouter()
    return events.enumerated().map {
      r.handle($0.element, time: Double($0.offset) * step, phase: phase, bindings: bindings)
    }
  }
  @Test func bothOrdersActivateOnlyOnRelease() {
    for order in [[2, 10, 8, 0], [8, 10, 2, 0]] {
      let out = run(order.map(KeyEvent.flags))
      #expect(out.dropLast().allSatisfy { $0.0 == nil && !$0.1 })
      #expect(out.last?.0 == .toggle)
    }
  }
  @Test func normalShortcutsPassThrough() {
    for e in [KeyEvent.down(8, 10, false), .pointer, .flags(14)] {
      let out = run([.flags(8), .flags(10), e, .flags(2), .flags(0)])
      #expect(out.allSatisfy { $0.0 == nil && !$0.1 })
    }
    #expect(
      run([.down(2, 0, false), .flags(2), .flags(10), .up(2), .flags(0)]).allSatisfy { $0.0 == nil }
    )
  }
  @Test func longHoldIsIgnored() {
    #expect(run([.flags(2), .flags(10), .flags(0)], step: 0.4).last?.0 == nil)
  }
  @Test func ordinaryTypingAlwaysPassesThrough() {
    var legacy = BindingKey.defaults
    legacy[.pause] = .init(0, 49)
    legacy[.cancel] = .init(0, 36)
    for phase in [Phase.idle, .paused, .recording, .transcribing, .cleaning] {
      for key in [49, 36, 0, 51, 48] {
        let events: [KeyEvent] = [.down(key, 0, false), .down(key, 0, true), .up(key)]
        for bindings in [BindingKey.defaults, legacy] {
          #expect(run(events, phase: phase, bindings: bindings).allSatisfy { $0.0 == nil && !$0.1 })
        }
      }
    }
    #expect(BindingKey.resolved(legacy)[.pause] == nil)
    #expect(BindingKey.resolved(legacy)[.cancel] == .escape)
    legacy[.pause] = .init(3, 49)
    let resolved = BindingKey.resolved(legacy)
    #expect(resolved[.pause] == .init(3, 49))
    #expect(run([.down(49, 3, false)], phase: .paused, bindings: resolved)[0].0 == .pause)
  }
  @Test func customizedKeysAndRecall() {
    var bindings = BindingKey.defaults
    bindings[.toggle] = .init(3, 36)
    #expect(run([.down(36, 3, false)], bindings: bindings)[0].0 == .toggle)
    #expect(run([.down(9, 9, false)])[0].0 == .recall)
    #expect(run([.down(53, 0, false)], phase: .cleaning)[0].0 == .cancel)
    #expect(run([.down(53, 0, false)])[0].1 == false)
  }
  @Test func escapeAlwaysCancelsAnActiveTake() {
    for phase in [Phase.recording, .paused, .transcribing, .cleaning] {
      var custom = BindingKey.defaults
      custom[.cancel] = .init(8, 51)
      let events: [KeyEvent] = [.down(53, 0, false), .down(53, 0, true), .up(53)]
      for bindings in [BindingKey.defaults, custom] {
        let result = run(events, phase: phase, bindings: bindings)
        #expect(result.compactMap(\.0) == [.cancel])
        #expect(result.allSatisfy { $0.1 })
      }
      #expect(run([.down(51, 8, false)], phase: phase, bindings: custom)[0].0 == .cancel)
    }
    #expect(run([.down(53, 0, false), .up(53)]).allSatisfy { $0.0 == nil && !$0.1 })
  }
}
struct SessionTests {
  @Test func recordPauseResumeFinishExactlyOnce() {
    var s = Session()
    #expect((s.apply(.pause)) == false)
    #expect((s.apply(.toggle)) == true)
    let id = s.id
    #expect(s.phase == .recording)
    #expect((s.apply(.pause)) == true)
    #expect(s.phase == .paused)
    #expect((s.apply(.pause)) == true)
    #expect(s.phase == .recording)
    #expect((s.apply(.toggle)) == true)
    #expect((s.apply(.toggle)) == false)
    #expect((s.recognized(id)) == true)
    #expect((s.recognized(id)) == false)
    #expect((s.complete(id)) == true)
    #expect((s.complete(id)) == false)
  }
  @Test func cancelCountdownSkipsMisfiresAndRunsFiveSeconds() {
    #expect(!CancelCountdown.applies(to: 1.9) && CancelCountdown.applies(to: 2))
    let countdown = CancelCountdown(at: 10)
    #expect(countdown.fraction(at: 10) == 0 && countdown.fraction(at: 12.5) == 0.5)
    #expect(!countdown.expired(at: 14.9) && countdown.expired(at: 15))
    #expect(countdown.fraction(at: 20) == 1)
  }
  @Test func cancellationInvalidatesEachStage() {
    for p in [Phase.recording, .paused, .transcribing, .cleaning] {
      var s = Session()
      _ = s.apply(.toggle)
      let old = s.id
      if p == .paused { _ = s.apply(.pause) }
      if p == .transcribing || p == .cleaning { _ = s.apply(.toggle) }
      if p == .cleaning { _ = s.recognized(old) }
      #expect((s.apply(.cancel)) == true)
      #expect(s.phase == .idle)
      _ = s.apply(.toggle)
      #expect((s.recognized(old)) == false)
      #expect((s.complete(old)) == false)
      #expect(s.phase == .recording)
    }
  }
}
struct FormattingTests {
  @Test(arguments: [
    ["Hello comma John period", "Hello, John."], ["Hello, comma, John, period.", "Hello, John."],
    ["What is an Oxford comma question mark", "What is an Oxford comma?"],
    ["Keep the trial period short.", "Keep the trial period short."],
    ["Time period of two weeks", "Time period of two weeks"],
    ["Hello full stop", "Hello."], ["Really question mark", "Really?"],
    ["Great exclamation mark!", "Great!"], ["One colon two semicolon three", "One: two; three"],
    ["Note open parentheses beta close parentheses", "Note (beta)"],
    ["She said open quote yes close quote period", "She said \"yes\"."],
    ["One new line two new paragraph three", "One\ntwo\n\nthree"],
    ["bullet point milk bullet point tea", "• milk\n• tea"],
    ["Ship it. Wait until tomorrow scratch that", "Ship it."],
    ["Discard the whole phrase scratch that", ""],
    ["I have a question mark on the page.", "I have a question mark on the page."],
  ]) func commands(_ pair: [String]) { #expect(FormatterEngine.commands(in: pair[0]) == pair[1]) }
  @Test func exactExample() {
    #expect(
      FormatterEngine.baseline(
        "Um, let's schedule it for Tuesday, actually no, Wednesday at five period", mode: .light,
        terms: []) == "Let's schedule it for Wednesday at five.")
  }
  @Test func dictionaryLongestSinglePassAndEscaped() {
    let terms = [Term("code", "X"), Term("code word", "code"), Term("a+b", "$1")]
    #expect(
      FormatterEngine.dictionary("Code word, code, a+b, decode.", terms) == "code, X, $1, decode.")
  }
  @Test func verbatimKeepsDisfluencies() {
    #expect(
      FormatterEngine.baseline("Um I I think so period", mode: .verbatim, terms: [])
        == "Um I I think so.")
  }
  @Test func fidelityGuards() {
    #expect(!FormatterEngine.faithful("Run on 80.", to: "Run on 8080.", terms: []))
    #expect(
      !FormatterEngine.faithful("Call Eve.", to: "Call Ayla.", terms: [Term("eye la", "Ayla")]))
    #expect(!FormatterEngine.faithful("Items one two", to: "Items\n• one\n• two", terms: []))
  }
}
private final class FakeField: FieldAccess {
  var state = FieldState("hello 👋 world", NSRange(location: 6, length: 2))
  var focused = true, writable = true, reportSuccess = true, writes = 0
  func read() -> FieldState? { focused ? state : nil }
  func select(_ range: NSRange) -> Bool {
    guard focused else { return false }
    state = FieldState(state.value, range)
    return true
  }
  func replaceSelected(_ text: String) -> Bool {
    guard focused, writable else { return false }
    writes += 1
    let value = (state.value as NSString).replacingCharacters(in: state.range, with: text)
    state = FieldState(
      value, NSRange(location: state.range.location + (text as NSString).length, length: 0))
    return reportSuccess
  }
}
private final class Board: ClipboardSink {
  var value = "previous"
  func put(_ text: String) -> Bool {
    value = text
    return true
  }
}
struct DeliveryTests {
  @Test func typingRefreshesOnlyTheOriginalFieldAndPreservesTypedText() throws {
    let field = FakeField(), board = Board()
    let captured = try #require(Destination(field))
    field.state = FieldState("Typed text \n", NSRange(location: 12, length: 0))
    let typed = field.state
    let refreshed = try #require(captured.atCurrentCaret())
    guard case .inserted(let undo) = Delivery().send("Dictation", id: UUID(), to: refreshed,
      clipboard: board, now: 0, countdown: 5) else {
      Issue.record("Dictation should insert at the caret after typing")
      return
    }
    #expect(field.state.value == "Typed text \nDictation")
    #expect(undo?.undo(at: 1) == true)
    #expect(field.state == typed)
    field.focused = false
    #expect(captured.atCurrentCaret() == nil)
  }
  @Test func nativePasteAcceptsChangingOrUnavailableAccessibilityText() throws {
    final class NativeEditor: NativePasteAccess {
      var usesNativePaste = true
      var current = true
      var state: FieldState? = FieldState("Original", NSRange(location: 8, length: 0))
      var pasted = [String]()
      func read() -> FieldState? { state }
      func select(_ range: NSRange) -> Bool { false }
      func replaceSelected(_ text: String) -> Bool { false }
      func isPasteTargetCurrent() -> Bool { current }
      func paste(_ text: String, before: FieldState?) -> NativePasteResult {
        pasted.append(text)
        return .dispatched
      }
    }
    let editor = NativeEditor(), clipboard = Board(), delivery = Delivery()
    let original = try #require(Destination(editor))
    editor.state = FieldState("New terminal output", NSRange(location: 19, length: 0))
    let id = UUID()
    guard case .pasteDispatched = delivery.send("Hello", id: id, to: original,
      clipboard: clipboard, now: 0, countdown: 5) else {
      Issue.record("Native Paste should tolerate changing accessibility text")
      return
    }
    #expect(delivery.lastReason == .pasteDispatched)
    guard case .duplicate = delivery.send("Hello", id: id, to: original,
      clipboard: clipboard, now: 0, countdown: 5) else {
      Issue.record("An unconfirmed native paste must not be repeated")
      return
    }
    editor.state = nil
    let unreadable = try #require(Destination(editor))
    guard case .pasteDispatched = delivery.send("Again", id: UUID(), to: unreadable,
      clipboard: clipboard, now: 0, countdown: 5) else {
      Issue.record("An unreadable focused editor should receive native Paste")
      return
    }
    editor.current = false
    guard case .clipboard = delivery.send("Different focus", id: UUID(), to: unreadable,
      clipboard: clipboard, now: 0, countdown: 5) else {
      Issue.record("Changed focus must use clipboard fallback")
      return
    }
    #expect(editor.pasted == ["Hello", "Again"])
    #expect(clipboard.value == "Different focus")
  }
  @Test func originalUnchangedFieldCanReceivePasteAfterFocusReturns() throws {
    let field = FakeField()
    let board = Board()
    let destination = try #require(Destination(field))
    field.focused = false
    #expect(!destination.isUnchanged())
    field.focused = true
    let delivery = Delivery()
    let result = delivery.send(
      "Hi", id: UUID(), to: destination, clipboard: board, now: 1, countdown: 5)
    guard case .inserted = result else {
      Issue.record("The restored original field should receive the dictation")
      return
    }
    #expect(field.state.value == "hello Hi world")
    #expect(field.writes == 1)
    #expect(board.value == "previous")
  }
  @Test func confirmedPasteStaysSuccessfulWhenFocusMovesBeforeUndoCheck() {
    final class Editor: FieldAccess {
      var didPaste = false
      func read() -> FieldState? {
        didPaste ? nil : FieldState("Draft ", NSRange(location: 6, length: 0))
      }
      func select(_ range: NSRange) -> Bool { false }
      func replaceSelected(_ text: String) -> Bool { false }
      func insert(_ text: String, replacing before: FieldState, expected: String) -> Bool {
        didPaste = text == "Hello" && expected == "Draft Hello"
        return didPaste
      }
    }
    let field = Editor(), board = Board()
    let result = Delivery().send("Hello", id: UUID(), to: Destination(field), clipboard: board,
                                 now: 1, countdown: 5)
    guard case .inserted(let undo) = result else {
      Issue.record("A confirmed insertion incorrectly triggered the clipboard preview")
      return
    }
    #expect(field.didPaste && undo == nil && board.value == "previous")
  }
  @Test func insertionLeavesClipboardAndUndoesUnicodeSelection() {
    let field = FakeField()
    let board = Board()
    let d = Delivery()
    let id = UUID()
    let before = field.state
    let dest = Destination(field)
    field.reportSuccess = false
    guard
      case .inserted(let token) = d.send(
        "🌱", id: id, to: dest, clipboard: board, now: 5, countdown: 5)
    else {
      Issue.record("Insertion failed")
      return
    }
    #expect(field.state.value == "hello 🌱 world")
    #expect(board.value == "previous")
    #expect(field.writes == 1)
    guard case .duplicate = d.send("🌱", id: id, to: dest, clipboard: board, now: 6, countdown: 5)
    else {
      Issue.record("Duplicate not suppressed")
      return
    }
    board.value = "new clipboard"
    #expect(token?.undo(at: 8) == true)
    #expect(field.state == before)
    #expect(board.value == "new clipboard")
    #expect(token?.undo(at: 9) == false)
  }
  @Test func fallbackOnChange() {
    for i in 0..<4 {
      let field = FakeField()
      let board = Board()
      let dest = Destination(field)
      if i == 0 { field.focused = false }
      if i == 1 { field.writable = false }
      if i == 2 { _ = field.select(NSRange(location: 0, length: 0)) }
      let result = Delivery().send(
        "Hi", id: UUID(), to: i == 3 ? nil : dest, clipboard: board, now: 0, countdown: 5)
      guard case .clipboard = result else {
        Issue.record("Expected clipboard")
        return
      }
      #expect(field.writes == 0)
      #expect(board.value == "Hi")
    }
  }
  @Test func refuseUnsafeUndo() {
    for i in 0..<4 {
      let f = FakeField()
      let board = Board()
      guard
        case .inserted(let t) = Delivery().send(
          "x", id: UUID(), to: Destination(f), clipboard: board, now: 0, countdown: 5)
      else {
        Issue.record("Receipt missing")
        return
      }
      if i == 0 { f.focused = false }
      if i == 1 { f.state = FieldState(f.state.value + "!", f.state.range) }
      if i == 2 { _ = f.select(NSRange(location: 0, length: 0)) }
      #expect(t?.undo(at: i == 3 ? 5 : 2) == false)
      #expect(f.writes == 1)
    }
  }
}
struct FeedbackTests {
  @Test func approvedOnlyJSONLAndSuggestions() throws {
    var a = Entry(
      raw: "use post grass", clean: "Use Postgrass.", model: "test", mode: .light, profile: .code,
      application: "Editor", seconds: 1, asrSeconds: 0.1, cleanSeconds: 0.2, dictionary: [],
      instruction: "Clean.")
    a.correction = "Use Postgres."
    var b = a
    b.id = UUID()
    b.approved = true
    let data = try Training.jsonl([a, b])
    let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
    #expect(lines.count == 1)
    #expect(lines[0].contains("Use Postgres."))
    #expect(lines[0].contains("use post grass"))
    #expect(a.clean == "Use Postgrass.")
    #expect(Training.suggestions([a, b]).first?.written == "Postgres")
  }
}

struct SpokenLayoutTests {
  @Test func newLinesSurviveAtEveryBoundary() {
    let cases = [("New line.", "\n"), ("Newline!", "\n"), ("New line, hello", "\nhello"),
                 ("Hello new line.", "Hello\n"), ("one new-line two", "one\ntwo"),
                 ("One new line. New line, two", "One\n\ntwo"),
                 ("The word new line is literal.", "The word new line is literal."),
                 ("A new line of products", "A new line of products")]
    for (input, expected) in cases {
      #expect(FormatterEngine.commands(in: input) == expected)
      for mode in Mode.allCases {
        let result = FormatterEngine.baseline(input, mode: mode, terms: [])
        #expect(result.filter { $0 == "\n" }.count == expected.filter { $0 == "\n" }.count)
      }
    }
  }
}

struct SpokenQuoteTests {
  @Test func pairedExplicitAndLiteralQuotes() {
    for (input, expected) in [
      ("Quote.", "\""), ("She said quote hello quote.", "She said \"hello\""),
      ("She said, quote, hello, quote.", "She said \"hello\""),
      ("Quote hello comma quote", "\"hello,\""),
      ("Quote hello period end quote", "\"hello.\""),
      ("Quote yes question mark unquote new line quote no exclamation mark quote", "\"yes?\"\n\"no!\""),
      ("The word quote is a noun.", "The word quote is a noun."),
      ("Send the insurance quote.", "Send the insurance quote."),
      ("She said open quote yes quote period", "She said \"yes\"."),
      ("Quote first quote and quote second quote", "\"first\" and \"second\"")
    ] {
      #expect(FormatterEngine.commands(in: input) == expected)
    }
  }
}
