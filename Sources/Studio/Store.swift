import AVFoundation
import AppKit
import DictationCore
import SwiftUI

struct Preferences: Codable {
  var showMenuBarIcon: Bool?
  var diagnosticLogging: Bool?
  var holdToTalk: Bool?
  var mode = Mode.light
  var model = ""  // The bundled model is the measured default.
  var undoSeconds = 5
  var keepAudio = false
  var useProfiles = false
  var profiles = [
    "com.apple.mail": Profile.email, "com.apple.MobileSMS": .messaging, "com.apple.Notes": .notes,
    "com.apple.dt.Xcode": .code,
  ]
  var bindings = BindingKey.defaults
}
struct Library: Codable {
  var feedback: [FeedbackNote]?
  var entries = [Entry]()
  var terms = [Term]()
  var preferences = Preferences()
}
enum Page: String, CaseIterable {
  case desk = "Dictation"
  case history = "History"
  case dictionary = "Dictionary"
  case settings = "Settings"
  case feedback = "Feedback"
  var icon: String {
    switch self {
    case .feedback: return "bubble.left"
    case .desk: return "waveform"
    case .history: return "clock.arrow.circlepath"
    case .dictionary: return "character.book.closed"
    case .settings: return "slider.horizontal.3"
    }
  }
}
/// Microphone levels change about eleven times a second. They live outside Studio
/// so that only the waveforms redraw while recording.
@MainActor final class LevelMeter: ObservableObject {
  @Published private(set) var levels = Array(repeating: 0.0, count: 20)
  func add(_ level: Double) { levels = levels.dropFirst() + [level] }
  func reset() { levels = Array(repeating: 0, count: 20) }
}

@MainActor final class Studio: ObservableObject {
  @Published var library = Library()
  @Published var dataRevision = 0
  let diagnostics: LocalDiagnostics
  var canChangeData: Bool { phase == .idle && !lockedLibrary }
  @Published var widgetHovered = false
  @Published var recordingLocked = false
  @Published var previewText = ""
  @Published var previewFraction = 1.0
  var receiptSpan = 3.0
  @Published var page = Page.desk
  @Published var phase = Phase.idle
  /// True while a cancelled take can still be kept. The take holds its phase until then.
  @Published private(set) var cancelling = false
  @Published private(set) var cancelFraction = 0.0
  /// True while the take waits for the Transform box to be filled in.
  @Published private(set) var asking = false
  @Published var ask = "" { didSet { if asking { onHUD(true) } } }
  /// Views show whole seconds, so only a new second redraws them.
  @Published private(set) var elapsedSeconds = 0
  var elapsed: Double = 0 {
    didSet { if Int(elapsed) != elapsedSeconds { elapsedSeconds = Int(elapsed) } }
  }
  let meter = LevelMeter()
  @Published var ready = false
  @Published var warming = false
  @Published var installing: String?
  @Published var learning: Action?
  @Published var message = ""
  @Published var notice = ""
  @Published var receipt = ""
  @Published var receiptIcon = "checkmark"
  @Published var remaining = 0
  @Published var mic = false
  @Published var access = false
  @Published var keysReady = false
  @Published var models = [Model]()
  var defaultModel: String = ""
  var selected: Model? {
    models.first {
      $0.file == (library.preferences.model.isEmpty ? defaultModel : library.preferences.model)
    }
  }
  let keys = Keys(), recorder = Recorder(), speech = SpeechEngine(), cleanup = CleanupEngine(),
    delivery = Delivery()
  /// Loaded only while a take is being transformed, so it costs no idle memory.
  let reshaper = CleanupEngine()
  private var reshapeReady: Task<String, Error>?
  let root: URL, resources: URL, runtime: URL
  var clipboard: ClipboardSink = Clipboard()
  var destinationProvider: () -> Destination? = { AXField().flatMap(Destination.init) }
  var onHUD: (Bool) -> Void = { _ in }
  var onOpenStudio: (Page) -> Void = { _ in }
  func hoverWidget(_ hover: Bool) {
    guard widgetHovered != hover else { return }
    widgetHovered = hover
    if phase == .idle && receipt.isEmpty { onHUD(true) }
  }
  func openFromWidget(_ page: Page) {
    hoverWidget(false)
    onOpenStudio(page)
  }
  var onMenu: () -> Void = {}
  private var state = Session(), ticket: UndoTicket?, file: URL?,
    inFlight: Task<Void, Never>?
  private var countdown: CancelCountdown?
  // What Keep has to do, and what the widget says if the countdown runs out.
  private var wasPaused = false, captureEnded = false, needsRetry = false
  private var discardReceipt = ("Cancelled", "xmark")
  private var capturedApp = "", capturedBundle = "", receiptUntil: Double = 0, undoUntil: Double = 0,
    lastAccessCheck: Double = 0, lockedLibrary = false
  private var timer: Timer?, observers = [NSObjectProtocol]()
  private var activePrefs = Preferences(), activeTerms = [Term](), activeExamples = [Entry]()
  private var generation = UUID()
  var uptime: Double { ProcessInfo.processInfo.systemUptime }
  init(root: URL = Files.root, resources: URL = Files.resources, runtime: URL? = nil) {
    self.diagnostics = LocalDiagnostics(root: root)
    self.root = root
    self.resources = resources
    self.runtime =
      runtime
      ?? resources.appendingPathComponent("../Helpers/Inference/llama-server").standardizedFileURL
  }
  func launch(interactive: Bool = true) {
    do {
      try Files.dir(root)
      try Files.dir(root.appendingPathComponent("Temporary"))
      try Files.dir(root.appendingPathComponent("Recordings"))
      let db = root.appendingPathComponent("Library.json")
      if Files.fm.fileExists(atPath: db.path) {
        do { library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: db)) } catch {
          lockedLibrary = true
          throw Issue(
            "The history file could not be read. Your library has been preserved at \(db.path).")
        }
      }
      for f
        in (try? Files.fm.contentsOfDirectory(
          at: root.appendingPathComponent("Temporary"), includingPropertiesForKeys: nil)) ?? []
      where f.pathExtension == "wav" { try? Files.fm.removeItem(at: f) }
      models = try Files.catalog(resources)
      defaultModel =
        (try String(
          contentsOf: resources.appendingPathComponent("DefaultModel.txt"), encoding: .utf8))
        .trimmingCharacters(in: .whitespacesAndNewlines)
    } catch { message = error.localizedDescription }
    let resolvedBindings = BindingKey.resolved(library.preferences.bindings)
    if library.preferences.bindings != resolvedBindings {
      library.preferences.bindings = resolvedBindings
      if !lockedLibrary { save() }
    }
    keys.usesHold = library.preferences.holdToTalk ?? true
    keys.locked = { [weak self] in self?.recordingLocked ?? false }
    keys.onHold = { [weak self] in self?.gesture($0) }
    keys.bindings = library.preferences.bindings
    // Shortcuts behave as idle during the countdown, so the dictation shortcut
    // arrives as a fresh press and Escape goes back to the app in front.
    keys.phase = { [weak self] in
      guard let self, !self.cancelling else { return .idle }
      return self.phase
    }
    keys.onAction = { [weak self] in self?.act($0) }
    recorder.onFailure = { [weak self] reason in Task { @MainActor in self?.failRecording(reason) }
    }
    if interactive {
      refreshPermissions()
      observers.append(
        NSWorkspace.shared.notificationCenter.addObserver(
          forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
          Task { @MainActor in
            guard let self else { return }
            if self.access, app?.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier {
              AXField.prepareAccessibility(for: app)
            }
            if self.ticket != nil {
              self.ticket = nil
              self.remaining = 0
            }
            if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
              self.stopLearning()
            }
          }
        })
      observers.append(
        NotificationCenter.default.addObserver(
          forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main
        ) { [weak self] note in
          guard let device = note.object as? AVCaptureDevice, device.hasMediaType(.audio) else {
            return
          }
          Task { @MainActor in
            // Usually an unrelated device; the recorder decides if ours is gone.
            self?.recorder.reconnectIfStopped()
          }
        })
    }
    timer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tick(interactive: interactive) }
    }
    log(.launched)
    warm()
  }
  func save() { _ = commit(library) }
  @discardableResult func commit(_ updated: Library) -> Bool {
    guard !lockedLibrary else { return false }
    do {
      let url = root.appendingPathComponent("Library.json")
      try JSONEncoder().encode(updated).write(to: url, options: .atomic)
      library = updated
      dataRevision += 1
      onMenu()
      try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
      return true
    } catch { message = "Couldn't save the local library. " + error.localizedDescription; return false }
  }
  func warm() {
    guard !warming, phase == .idle, !lockedLibrary else { return }
    warming = true
    ready = false
    let stamp = UUID()
    generation = stamp
    Task {
      defer {
        warming = false
        onMenu()
      }
      do {
        try await speech.prepare(folder: resources.appendingPathComponent("Models/Speech"))
        if library.preferences.mode != .verbatim {
          if let selected, let path = Files.model(selected, resources: resources) {
            do { try await cleanup.prepare(model: path, runtime: runtime) } catch {
              message =
                "Speech is ready. Local cleanup rules are active. " + error.localizedDescription
            }
          } else {
            await cleanup.stop()
            message = "Speech is ready. Select an installed cleanup model in Settings."
          }
        } else {
          await cleanup.stop()
        }
        if generation == stamp { ready = true; log(.modelsReady, model: selected?.name) }
      } catch { log(.modelFailure, errorCode: (error as NSError).code); message = error.localizedDescription }
    }
  }
  func install(_ model: Model) {
    guard installing == nil else { return }
    installing = model.id
    Task {
      defer { installing = nil }
      do { try await Files.install(model) } catch { message = error.localizedDescription }
    }
  }
  func refreshPermissions() {
    let previous = [mic, access, keysReady]
    // This runs every 1.2 seconds. Publish only real changes, or every view redraws.
    let hasMic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    if mic != hasMic { mic = hasMic }
    let granted = AXIsProcessTrusted()
    if granted && !access {
      AXField.prepareAccessibility(for: NSWorkspace.shared.frontmostApplication)
    }
    if access != granted { access = granted }
    var listening = false
    if granted { listening = keys.start() } else { keys.stop() }
    if keysReady != listening { keysReady = listening }
    if !keysReady { stopLearning() }
    if previous != [mic, access, keysReady] { log(.permissionsChanged) }
  }
  func permissions(_ kind: String) {
    switch kind {
    case "Microphone":
      if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
          DispatchQueue.main.async { self?.refreshPermissions() }
        }
        return
      }
    default: break
    }
    let request = PermissionRequest(kind, access: AXIsProcessTrusted())
    Task {
      await Task.detached { request.clearStaleApprovals() }.value
      switch request.anchor {
      case "Accessibility":
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
      case "ListenEvent": _ = CGRequestListenEventAccess()
      default: break
      }
      if let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + request.anchor)
      {
        NSWorkspace.shared.open(url)
      }
    }
  }
  func learn(_ action: Action) {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    learning = action
    keys.learn = { [weak self] binding in
      guard let self else { return }
      self.learning = nil
      if binding == .escape && action != .cancel {
        self.message = "Escape is reserved for cancelling dictation."
        return
      }
      if self.library.preferences.bindings.contains(where: {
        $0.key != action && $0.value == binding
      }) {
        self.message = "That shortcut is assigned to another action."
        return
      }
      if !binding.isAllowed(for: action) {
        self.message = "Include a modifier so ordinary typing stays available during dictation."
        return
      }
      self.library.preferences.bindings[action] = binding
      self.keys.bindings = self.library.preferences.bindings
      self.save()
    }
  }
  func stopLearning() {
    guard learning != nil || keys.learn != nil else { return }
    keys.endLearn()
    learning = nil
  }
  func gesture(_ effect: HoldEffect) {
    if cancelling {
      // Releasing the hold after clicking cancel must not submit the take.
      if effect == .start || effect == .lock { keepAndFinish() }
      return
    }
    switch effect {
    case .start:
      if phase == .idle {
        recordingLocked = false
        begin()
      }
    case .lock: act(.lock)
    case .finish: if phase == .recording || phase == .paused { finish() }
    case .cancel: if phase == .recording || phase == .paused { cancel() }
    case .arm, .disarm: break
    }
  }
  func act(_ action: Action) {
    if cancelling {
      switch action {
      case .cancel:
        discard()
      case .toggle, .lock: keepAndFinish()
      case .pause, .recall: break
      }
      return
    }
    if action == .recall {
      guard phase == .idle else { return }
      guard let latest = library.entries.first else {
        toast("Nothing to paste yet", "text.badge.minus")
        return
      }
      let result = delivery.send(latest.correction ?? latest.clean, id: UUID(), to: destinationProvider(),
                                 clipboard: clipboard, now: uptime, countdown: library.preferences.undoSeconds)
      log(.pasteBack, session: latest.id, outcome: delivery.lastReason.rawValue)
      show(result, reason: delivery.lastReason, text: latest.correction ?? latest.clean)
      return
    }
    if asking {
      switch action {
      case .cancel: cancel()
      case .toggle, .lock: submitTransform()
      case .pause, .recall: break
      }
      return
    }
    switch action {
    case .toggle:
      if phase == .idle {
        recordingLocked = true
        begin()
      } else if phase == .recording || phase == .paused {
        finish()
      }
    case .lock:
      if phase == .idle {
        recordingLocked = true
        begin()
      } else if phase == .recording || phase == .paused {
        recordingLocked = true
        onHUD(true)
      }
    case .pause:
      guard state.apply(.pause) else { return }
      do {
        if state.phase == .paused {
          elapsed = recorder.elapsed
          recorder.pause()
          log(.paused, session: state.id)
        } else {
          try recorder.resume()
          log(.resumed, session: state.id)
        }
        sync()
      } catch { failRecording(error.localizedDescription) }
    case .cancel: cancel()
    case .recall: break
    }
  }
  var reshapeModel: (name: String, url: URL)? {
    for file in ReshapeNode.models {
      guard let model = models.first(where: { $0.file == file }),
        let url = Files.model(model, resources: resources)
      else { continue }
      return (model.name, url)
    }
    return nil
  }
  /// Stops the take and asks what to do with it. Transcription starts at once and
  /// the model loads while the request is being typed.
  func transform() {
    guard !cancelling, !asking, phase == .recording || phase == .paused else { return }
    guard let model = reshapeModel else {
      message = "Download a Gemma or Qwen model in Settings to use Transform."
      openFromWidget(.settings)
      return
    }
    let engine = reshaper, runtime = runtime
    reshapeReady = Task {
      try await engine.prepare(model: model.url, runtime: runtime)
      return model.name
    }
    ask = ""
    asking = true
    log(.transformRequested, session: state.id)
    finish()
  }
  /// An empty request inserts the take as usual.
  func submitTransform() {
    guard asking, !cancelling else { return }
    asking = false
    onHUD(true)
  }
  private func endTransform() {
    asking = false
    ask = ""
    reshapeReady?.cancel()
    reshapeReady = nil
    Task { await reshaper.stop() }
  }
  private func begin() {
    guard ready, !warming else {
      log(.recordingFailed, outcome: warming ? "warming_models" : "models_unavailable")
      toast(warming ? "Warming local models" : "Open Settings to prepare models", "cpu")
      return
    }
    guard
      recorder.fixtureInput != nil
        || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    else {
      log(.recordingFailed, outcome: "microphone_permission")
      message = "Allow Microphone in Settings to record."
      permissions("Microphone")
      return
    }
    captureContext()
    let path = root.appendingPathComponent("Temporary/\(UUID().uuidString).wav")
    do {
      try recorder.start(path)
      file = path
      _ = state.apply(.toggle)
      log(.recordingStarted, session: state.id)
      sync()
      onHUD(true)
    } catch {
      try? Files.fm.removeItem(at: path)
      message = error.localizedDescription
      log(.recordingFailed, outcome: "audio_engine", errorCode: (error as NSError).code)
      toast("Microphone unavailable", "mic.slash")
    }
  }
  private func captureContext() {
    stopLearning()
    notice = ""
    previewText = ""
    receipt = ""
    remaining = 0
    ticket = nil
    elapsed = 0
    meter.reset()
    let app = NSWorkspace.shared.frontmostApplication
    capturedApp = app?.localizedName ?? ""
    capturedBundle = app?.bundleIdentifier ?? ""
    activePrefs = library.preferences
    activeTerms = library.terms
    activeExamples = Array(library.entries.filter(\.approved).prefix(3))
  }
  // Focus can briefly be unavailable while an app switches pages or renders an
  // editor. Resolve it at delivery time and let those transitions settle.
  private func currentDestination() async throws -> Destination? {
    for attempt in 0..<4 {
      try Task.checkCancellation()
      if let target = destinationProvider() { return target }
      if attempt < 3 { try await Task.sleep(nanoseconds: 100_000_000) }
    }
    return nil
  }
  // Uses the production finishing, history, formatting and delivery pipeline for a recorded fixture.
  func runFixture(_ url: URL, duration: Double) throws {
    guard ready, phase == .idle else { throw Issue("The studio is busy.") }
    captureContext()
    let owned = root.appendingPathComponent("Temporary/\(UUID().uuidString).wav")
    try Files.fm.copyItem(at: url, to: owned)
    file = owned
    _ = state.apply(.toggle)
    sync()
    elapsed = duration
    finish(fixture: true)
  }
  private func finish(fixture: Bool = false) {
    guard let path = file, state.apply(.toggle) else { return }
    if !fixture {
      if phase != .paused { elapsed = recorder.elapsed }
      recorder.stop()
    }
    sync()
    onHUD(true)
    process(path)
  }
  // Also the retry path when a failed transcription is kept.
  private func process(_ path: URL) {
    let token = state.id
    let duration = elapsed
    let prefs = activePrefs
    let terms = activeTerms
    let profile = prefs.useProfiles ? prefs.profiles[capturedBundle] ?? .standard : .standard
    let prompt = FormatterEngine.prompt(prefs.mode, profile, terms: terms, examples: activeExamples)
    let model = prefs.mode == .verbatim ? "Verbatim" : selected?.name ?? "Local rules"
    let app = capturedApp
    inFlight = Task {
      // This task owns the file once transcription starts, including cancellation.
      // A failure hands it back so the take can still be kept.
      var handedBack = false
      defer { if !handedBack { try? Files.fm.removeItem(at: path) } }
      do {
        let started = uptime
        let raw = try await speech.transcribe(path)
        guard state.recognized(token), !Task.isCancelled else { return }
        sync()
        let recognized = uptime
        log(.transcribed, session: token, seconds: recognized - started)
        let output: String
        let detail: String?
        do {
          if prefs.mode != .verbatim {
            guard let selected, let path = Files.model(selected, resources: resources) else {
              throw Issue("Cleanup model unavailable.")
            }
            try await cleanup.prepare(model: path, runtime: runtime)
          }
          (output, detail) = try await cleanup.edit(
            raw, mode: prefs.mode, terms: terms, instruction: prompt)
        } catch {
          output = FormatterEngine.baseline(raw, mode: prefs.mode, terms: terms)
          detail = "Cleanup unavailable · light rules used"
        }
        var cleanSeconds = uptime - recognized
        // Finish the work during a countdown or an open Transform box, but
        // deliver only if the take is kept and the box is submitted.
        while cancelling || asking { try await Task.sleep(nanoseconds: 30_000_000) }
        guard !output.isEmpty else {
          guard !Task.isCancelled, state.complete(token) else { return }
          endTransform()
          file = nil
          sync()
          toast("No text to insert", "text.badge.minus")
          return
        }
        if detail != nil { log(.cleanupFallback, session: token) }
        var final = output, usedModel = model, usedPrompt = prompt
        var transformFailed = false
        let request = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        if let loading = reshapeReady, !request.isEmpty {
          let started = uptime
          do {
            let name = try await loading.value
            final = try await reshaper.reshape(output, request: request)
            usedModel = ReshapeNode.name + " · " + name
            usedPrompt = ReshapeNode.prompt + "\nRequest: " + request
            log(.transformed, session: token, seconds: uptime - started)
          } catch {
            try Task.checkCancellation()
            transformFailed = true
            log(.transformFailed, session: token, errorCode: (error as NSError).code)
          }
          cleanSeconds += uptime - started
          // A cancel pressed while the model was working still applies.
          while cancelling { try await Task.sleep(nanoseconds: 30_000_000) }
        }
        let target = try await currentDestination()
        guard !Task.isCancelled, state.complete(token) else { return }
        // Capture and insert without yielding back to the main run loop, so
        // the focused field and selection are as recent as possible.
        endTransform()
        let result = delivery.send(
          final, id: token, to: target, clipboard: clipboard, now: uptime,
          countdown: prefs.undoSeconds)
        var e = Entry(
          raw: raw, clean: final, model: detail.map { usedModel + " · " + $0 } ?? usedModel,
          mode: prefs.mode, profile: profile, application: app, seconds: duration,
          asrSeconds: recognized - started, cleanSeconds: cleanSeconds, dictionary: terms,
          instruction: usedPrompt)
        e.id = token
        if prefs.keepAudio {
          let name = e.id.uuidString + ".wav"
          do {
            try Files.fm.moveItem(at: path, to: root.appendingPathComponent("Recordings/" + name))
            e.audioFile = name
          } catch { message = "Recording could not be archived." }
        }
        library.entries.insert(e, at: 0)
        save()
        file = nil
        notice = detail ?? ""
        sync()
        log(.delivery, session: token, seconds: e.cleanSeconds, model: model, outcome: delivery.lastReason.rawValue)
        show(result, reason: delivery.lastReason, text: final)
        if transformFailed, !receipt.isEmpty {
          receipt = "Couldn't transform · kept as spoken"
          receiptUntil = max(receiptUntil, uptime + 3)
          onHUD(true)
        }
      } catch {
        guard state.id == token else { return }
        handedBack = true
        needsRetry = true
        message = error.localizedDescription
        log(.processingFailed, session: token, outcome: phase.rawValue, errorCode: (error as NSError).code)
        startCancelling("Transcription stopped", "exclamationmark.circle")
      }
    }
  }
  func cancel() { startCancelling("Cancelled", "xmark") }
  /// Holds the take for a few seconds so an accidental cancel can be reversed.
  private func startCancelling(_ receipt: String, _ icon: String) {
    guard phase != .idle else { return }
    discardReceipt = (receipt, icon)
    guard !cancelling else { return }
    if phase == .recording || phase == .paused { elapsed = recorder.elapsed }
    guard CancelCountdown.applies(to: elapsed) else {
      discard()
      return
    }
    wasPaused = phase == .paused
    if phase == .recording { recorder.pause() }
    countdown = CancelCountdown(at: uptime)
    cancelFraction = 0
    cancelling = true
    log(.cancelling, session: state.id)
    sync()
  }
  func keep() {
    guard cancelling else { return }
    let retry = needsRetry, ended = captureEnded
    endCountdown()
    log(.kept, session: state.id)
    switch phase {
    case .recording, .paused:
      recordingLocked = true  // The hold keys are no longer down.
      do {
        if ended { throw Issue("The recording was interrupted.") }
        if !wasPaused { try recorder.resume() }
        sync()
      } catch {
        // The microphone is gone, so transcribe what was captured.
        finish()
      }
    case .transcribing, .cleaning:
      sync()
      if retry, let file { process(file) }
    case .idle: break
    }
  }
  /// The dictation shortcut during the countdown inserts the take as usual.
  private func keepAndFinish() {
    guard phase == .recording || phase == .paused else {
      keep()
      return
    }
    endCountdown()
    log(.kept, session: state.id)
    finish()
  }
  private func endCountdown() {
    countdown = nil
    cancelling = false
    cancelFraction = 0
    captureEnded = false
    needsRetry = false
  }
  /// Drops the active take immediately.
  func discard() {
    let ownsFile = phase == .recording || phase == .paused || needsRetry
    let token = state.id
    guard state.apply(.cancel) else { return }
    let receipt = discardReceipt
    discardReceipt = ("Cancelled", "xmark")
    endCountdown()
    endTransform()
    log(.cancelled, session: token)
    inFlight?.cancel()
    recorder.stop()
    if ownsFile, let file { try? Files.fm.removeItem(at: file) }
    self.file = nil
    sync()
    toast(receipt.0, receipt.1)
  }
  func failRecording(_ reason: String) {
    if phase == .recording || phase == .paused {
      message = reason
      captureEnded = true
      startCancelling("Recording interrupted", "mic.slash")
      recorder.stop()
    }
  }
  func sync() {
    phase = state.phase
    onMenu()
    onHUD(true)
  }
  func show(_ result: DeliveryResult, reason: DeliveryReason, text: String) {
    switch result {
    case .inserted(let token):
      toast("Pasted", "checkmark")
      ticket = token
      remaining = token == nil ? 0 : library.preferences.undoSeconds
      undoUntil = uptime + Double(remaining)
      receiptUntil = uptime + 0.95
      onMenu()
    case .pasteDispatched:
      toast("Paste sent", "doc.on.clipboard")
      receiptUntil = uptime + 0.95
      onMenu()
    case .clipboard, .retained:
      // Editors can reformat a successful paste or stop exposing their value.
      // Never reveal the transcript or claim failure on an inconclusive readback.
      if reason == .editUnconfirmed {
        dismissReceipt()
        onMenu()
        return
      }
      let copied: Bool
      if case .clipboard = result { copied = true } else { copied = false }
      toast(
        copied ? "Copied to clipboard" : "Saved in History", copied ? "doc.on.clipboard" : "clock")
      guard reason == .missingField else {
        receiptUntil = uptime + 0.95
        return
      }
      previewText = text
      previewFraction = 1
      receiptSpan = 6
      receiptUntil = uptime + receiptSpan

    case .duplicate: break
    }
    onHUD(true)
  }
  func copyPreview() {
    guard !previewText.isEmpty else { return }
    if clipboard.put(previewText) { toast("Copied", "checkmark") }
  }
  func dismissReceipt() {
    previewText = ""
    receipt = ""
    remaining = 0
    ticket = nil
    onHUD(false)
  }

  func undo() {
    let ok = ticket?.undo(at: uptime) == true
    log(.undo, outcome: ok ? "restored" : "declined")
    toast(
      ok ? "Insertion undone" : "Text changed · undo expired", ok ? "arrow.uturn.backward" : "lock")
  }
  func toast(_ text: String, _ icon: String) {
    previewText = ""
    previewFraction = 1
    receiptSpan = 3
    receipt = text
    receiptIcon = icon
    ticket = nil
    remaining = 0
    receiptUntil = uptime + 3.0
    onHUD(true)
    onMenu()
  }
  func tick(interactive: Bool) {
    if interactive { keys.followSecureInput() }
    if let countdown {
      cancelFraction = countdown.fraction(at: uptime)
      if countdown.expired(at: uptime) { discard() }
    }
    if phase == .recording && !cancelling {
      elapsed = recorder.elapsed
      meter.add(recorder.power)
    }
    if phase == .idle && !receipt.isEmpty {
      if !previewText.isEmpty {
        previewFraction = min(1, max(0, (receiptUntil - uptime) / receiptSpan))
      }
      if uptime >= receiptUntil {
        receipt = ""
        previewText = ""
        onHUD(false)
        onMenu()
      }
    }
    if ticket != nil {
      let left = max(0, Int(ceil(undoUntil - uptime)))
      if remaining != left {
        remaining = left
        if left == 0 { ticket = nil }
        onMenu()
      }
    }
    if interactive, uptime - lastAccessCheck > 1.2 {
      lastAccessCheck = uptime
      refreshPermissions()
    }
  }
  func shutdown() async {
    timer?.invalidate()
    keys.stop()
    discard()
    await cleanup.stop()
    await reshaper.stop()
  }
}
