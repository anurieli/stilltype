import AVFoundation
import Accelerate
import Foundation

/// Both hardware input and the muted acceptance-test player use the same tap,
/// file writer, meter, pause gate, and stop path.
final class Recorder {
  private let lock = NSLock()
  private(set) var engine: AVAudioEngine?
  private var converter: AVAudioConverter?
  private var reconnecting = false, take = 0
  private var node: AVAudioNode?
  private var writer: AVAudioFile?
  private var paused = false
  private var sampleRate = 16000.0
  private var frames: AVAudioFramePosition = 0
  private var level = 0.0
  private var routeObserver: NSObjectProtocol?
  private var failureSent = false
  var fixtureInput: URL?
  var onFailure: (String) -> Void = { _ in }
  var elapsed: Double { lock.withLock { Double(frames) / sampleRate } }
  var power: Double { lock.withLock { level } }

  func start(_ path: URL) throws {
    stop()
    do {
      try connect { format in
        let output = try AVAudioFile(
          forWriting: path,
          settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
          ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        self.lock.withLock {
          self.writer = output
          self.frames = 0
          self.sampleRate = format.sampleRate
          self.paused = false
          self.level = 0
          self.failureSent = false
        }
      }
    } catch {
      stop()
      throw error
    }
  }
  /// Builds and starts a capture graph for the current input. `ready` runs once
  /// the format is known and before any audio arrives.
  private func connect(_ ready: (AVAudioFormat) throws -> Void) throws {
    let graph = AVAudioEngine()
    let tapNode: AVAudioNode
    var player: AVAudioPlayerNode?
    if let fixtureInput {
      let source = try AVAudioFile(forReading: fixtureInput)
      let p = AVAudioPlayerNode()
      graph.attach(p)
      graph.connect(p, to: graph.mainMixerNode, format: source.processingFormat)
      graph.mainMixerNode.outputVolume = 0
      p.scheduleFile(source, at: nil)
      player = p
      tapNode = p
    } else {
      let input = graph.inputNode
      guard input.inputFormat(forBus: 0).channelCount > 0 else {
        throw Issue("No microphone is connected.")
      }
      tapNode = input
    }
    let format = tapNode.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw Issue("The audio input has no available channels.")
    }
    try ready(format)
    engine = graph
    node = tapNode
    tapNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      self?.receive(buffer)
    }
    routeObserver = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: graph, queue: .main
    ) { [weak self, weak graph] _ in
      guard let self, let graph, self.engine === graph else { return }
      self.reconnectIfStopped()
    }
    graph.prepare()
    try graph.start()
    player?.play()
  }
  /// Bluetooth microphones change mode moments after capture starts, which stops
  /// the engine. Reconnect to the current input and keep writing the same take.
  func reconnectIfStopped() {
    guard engine?.isRunning != true, !reconnecting, lock.withLock({ writer != nil }) else { return }
    reconnecting = true
    reconnect(attempt: 1, take: take)
  }
  private func reconnect(attempt: Int, take: Int) {
    guard take == self.take else { return }
    disconnect()
    do {
      try connect { _ in }
      reconnecting = false
    } catch {
      disconnect()
      guard attempt < 15 else {
        reconnecting = false
        onFailure("The microphone stopped responding. Choose a microphone and start again.")
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
        self?.reconnect(attempt: attempt + 1, take: take)
      }
    }
  }
  /// The take keeps the format it started with, so a new input may need converting.
  private func matched(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws
    -> AVAudioPCMBuffer
  {
    if buffer.format == format { return buffer }
    if converter?.inputFormat != buffer.format || converter?.outputFormat != format {
      converter = AVAudioConverter(from: buffer.format, to: format)
    }
    let ratio = format.sampleRate / buffer.format.sampleRate
    guard let converter,
      let output = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
    else { throw Issue("The new microphone format is not supported.") }
    var supplied = false
    var failure: NSError?
    converter.convert(to: output, error: &failure) { _, status in
      status.pointee = supplied ? .noDataNow : .haveData
      defer { supplied = true }
      return supplied ? nil : buffer
    }
    if let failure { throw failure }
    return output
  }
  private func receive(_ buffer: AVAudioPCMBuffer) {
    var failure: String?
    lock.withLock {
      guard !paused, let writer, !failureSent else { return }
      do {
        let output = try matched(buffer, to: writer.processingFormat)
        if output.frameLength > 0 { try writer.write(from: output) }
        frames += AVAudioFramePosition(output.frameLength)
        if let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
          var rms: Float = 0
          vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
          level = max(0, min(1, (20 * log10(Double(max(rms, 0.00001))) + 55) / 55))
        }
      } catch {
        failure = error.localizedDescription
        failureSent = true
      }
    }
    if let failure { DispatchQueue.main.async { [weak self] in self?.onFailure(failure) } }
  }
  func pause() {
    lock.withLock {
      paused = true
      level = 0
    }
  }
  func resume() throws {
    guard engine?.isRunning == true || reconnecting else { throw Issue("Microphone disconnected.") }
    lock.withLock { paused = false }
  }
  func stop() {
    take += 1  // Abandons any reconnect still waiting to run.
    reconnecting = false
    disconnect()
    lock.withLock {
      writer = nil
      converter = nil
      paused = true
    }
  }
  private func disconnect() {
    if let routeObserver {
      NotificationCenter.default.removeObserver(routeObserver)
      self.routeObserver = nil
    }
    engine?.stop()
    node?.removeTap(onBus: 0)
    node = nil
    engine = nil
  }
}
