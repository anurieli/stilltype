import AVFoundation
import Accelerate
import Foundation

/// Both hardware input and the muted acceptance-test player use the same tap,
/// file writer, meter, pause gate, and stop path.
final class Recorder {
  private let lock = NSLock()
  private var engine: AVAudioEngine?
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
    let output = try AVAudioFile(
      forWriting: path,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
        AVNumberOfChannelsKey: format.channelCount, AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
      ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    lock.withLock {
      writer = output
      frames = 0
      sampleRate = format.sampleRate
      paused = false
      level = 0
      failureSent = false
    }
    engine = graph
    node = tapNode
    tapNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      self?.receive(buffer)
    }
    do {
      graph.prepare()
      try graph.start()
      player?.play()
    } catch {
      stop()
      throw error
    }
    routeObserver = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: graph, queue: .main
    ) { [weak self, weak graph] _ in
      guard let self, let graph, self.engine === graph, !graph.isRunning else { return }
      self.onFailure(
        "Audio routing changed and capture stopped. Choose a microphone and start again.")
    }
  }
  private func receive(_ buffer: AVAudioPCMBuffer) {
    var failure: String?
    lock.withLock {
      guard !paused, let writer, !failureSent else { return }
      do {
        try writer.write(from: buffer)
        frames += AVAudioFramePosition(buffer.frameLength)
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
    guard engine?.isRunning == true else { throw Issue("Microphone disconnected.") }
    lock.withLock { paused = false }
  }
  func stop() {
    if let routeObserver {
      NotificationCenter.default.removeObserver(routeObserver)
      self.routeObserver = nil
    }
    engine?.stop()
    node?.removeTap(onBus: 0)
    node = nil
    engine = nil
    lock.withLock {
      writer = nil
      paused = true
    }
  }
}
