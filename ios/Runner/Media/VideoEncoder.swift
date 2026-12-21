import AVFoundation

/// Re-encodes a video for HD posts, mirroring VideoEncoder.kt's contract:
///
/// - H.264 **Main** profile with no B-frames (frame reordering off), AAC
///   audio, in an MP4 with the moov atom at the front (faststart via
///   `shouldOptimizeForNetworkUse`). Main is what the Cloud API spec asks
///   for; Android can only get High there.
/// - Turned upright (the track's preferred transform is baked in) and
///   scaled to fit `targetWidth`×`targetHeight` (0 = keep the upright size).
///   Dart passes upright, even, aspect-correct dimensions.
/// - Capped at 30 fps (sources at or below that keep their rate).
/// - Average bitrate `targetVideoKbps` (≤ 0 lets the encoder choose).
/// - `startMs`/`endMs` trim one clip; -1/-1 is the whole file.
///
/// One job at a time; starting one cancels the last. A cancelled job sends
/// no event (Dart completes its own wait), deleting its partial output.
/// Events: `{type: progress, progress}`, `{type: completed, outputPath}`,
/// `{type: error, message}` — all delivered through `emit` on the main
/// thread by the caller.
final class VideoEncoder {
  typealias Emit = ([String: Any]) -> Void

  private static let maxFps: Float = 30
  private var job: EncodeJob?

  func encode(
    inputPath: String,
    outputPath: String,
    targetWidth: Int,
    targetHeight: Int,
    targetVideoKbps: Int,
    startMs: Int64,
    endMs: Int64,
    emit: @escaping Emit
  ) {
    cancel()
    let job = EncodeJob(
      input: URL(fileURLWithPath: inputPath),
      output: URL(fileURLWithPath: outputPath),
      target: CGSize(width: targetWidth, height: targetHeight),
      videoKbps: targetVideoKbps,
      startMs: startMs,
      endMs: endMs,
      maxFps: Self.maxFps,
      emit: emit
    )
    self.job = job
    job.start()
  }

  func cancel() {
    job?.cancel()
    job = nil
  }
}

private final class EncodeJob {
  init(
    input: URL, output: URL, target: CGSize, videoKbps: Int,
    startMs: Int64, endMs: Int64, maxFps: Float, emit: @escaping VideoEncoder.Emit
  ) {
    self.input = input
    self.output = output
    self.target = target
    self.videoKbps = videoKbps
    self.startMs = startMs
    self.endMs = endMs
    self.maxFps = maxFps
    self.emit = emit
  }

  private let input: URL
  private let output: URL
  private let target: CGSize
  private let videoKbps: Int
  private let startMs: Int64
  private let endMs: Int64
  private let maxFps: Float
  private let emit: VideoEncoder.Emit

  private let work = DispatchQueue(label: "hd_status.encode")
  private let videoQueue = DispatchQueue(label: "hd_status.encode.video")
  private let audioQueue = DispatchQueue(label: "hd_status.encode.audio")
  private let lock = NSLock()
  private var cancelledFlag = false
  private var finished = false
  private var reader: AVAssetReader?
  private var writer: AVAssetWriter?
  private var lastProgressAt = Date.distantPast

  private var cancelled: Bool {
    lock.lock(); defer { lock.unlock() }
    return cancelledFlag
  }

  func start() {
    work.async { [self] in
      do {
        try run()
      } catch {
        fail(error.localizedDescription)
      }
    }
  }

  func cancel() {
    lock.lock()
    cancelledFlag = true
    lock.unlock()
    reader?.cancelReading()
    writer?.cancelWriting()
    try? FileManager.default.removeItem(at: output)
  }

  // MARK: - Pipeline

  private func run() throws {
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: output)

    let asset = AVURLAsset(url: input, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    guard let videoTrack = asset.tracks(withMediaType: .video).first else {
      throw MediaError.unreadable("This file has no video track")
    }
    let audioTrack = asset.tracks(withMediaType: .audio).first
    let duration = asset.duration
    guard duration.isNumeric, duration > .zero else { throw MediaError.unreadable("Unreadable/unsupported video") }

    // Time range: the clip, or the whole file.
    var range = CMTimeRange(start: .zero, duration: duration)
    if startMs >= 0 && endMs > startMs {
      let start = CMTime(value: startMs, timescale: 1000)
      let end = CMTimeMinimum(CMTime(value: endMs, timescale: 1000), duration)
      if end > start { range = CMTimeRange(start: start, end: end) }
    }

    // Upright size, render size and the transform that maps one to the other.
    let natural = videoTrack.naturalSize
    let preferred = videoTrack.preferredTransform
    let uprightRect = CGRect(origin: .zero, size: natural).applying(preferred)
    let upright = CGSize(width: abs(uprightRect.width), height: abs(uprightRect.height))
    let render: CGSize = target.width > 0 && target.height > 0
      ? target
      : CGSize(width: even(upright.width), height: even(upright.height))
    let scale = min(render.width / upright.width, render.height / upright.height)
    let transform = preferred
      .concatenating(CGAffineTransform(translationX: -uprightRect.minX, y: -uprightRect.minY))
      .concatenating(CGAffineTransform(scaleX: scale, y: scale))
      .concatenating(CGAffineTransform(
        translationX: (render.width - upright.width * scale) / 2,
        y: (render.height - upright.height * scale) / 2
      ))

    let sourceFps = videoTrack.nominalFrameRate
    let fps = Int32((sourceFps > 0 ? min(sourceFps, maxFps) : maxFps).rounded())

    let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
    layer.setTransform(transform, at: .zero)
    let instruction = AVMutableVideoCompositionInstruction()
    instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
    instruction.layerInstructions = [layer]
    let composition = AVMutableVideoComposition()
    composition.renderSize = render
    composition.frameDuration = CMTime(value: 1, timescale: fps)
    composition.instructions = [instruction]

    // Reader.
    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = range
    let videoOutput = AVAssetReaderVideoCompositionOutput(
      videoTracks: [videoTrack],
      videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
    )
    videoOutput.videoComposition = composition
    videoOutput.alwaysCopiesSampleData = false
    guard reader.canAdd(videoOutput) else { throw MediaError.unreadable("Can't read this video") }
    reader.add(videoOutput)

    var audioOutput: AVAssetReaderTrackOutput?
    var channels = 2
    if let audioTrack {
      if let desc = audioTrack.formatDescriptions.first,
         let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc as! CMAudioFormatDescription) {
        channels = max(1, min(2, Int(asbd.pointee.mChannelsPerFrame)))
      }
      let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 44100,
        AVNumberOfChannelsKey: channels,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
      output.alwaysCopiesSampleData = false
      if reader.canAdd(output) {
        reader.add(output)
        audioOutput = output
      }
    }

    // Writer.
    let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true // moov first (faststart)

    var compression: [String: Any] = [
      AVVideoProfileLevelKey: AVVideoProfileLevelH264MainAutoLevel,
      AVVideoH264EntropyModeKey: AVVideoH264EntropyModeCABAC,
      AVVideoAllowFrameReorderingKey: false, // no B-frames
      AVVideoExpectedSourceFrameRateKey: fps,
      AVVideoMaxKeyFrameIntervalKey: Int(fps) * 2,
    ]
    if videoKbps > 0 { compression[AVVideoAverageBitRateKey] = videoKbps * 1000 }
    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: Int(render.width),
      AVVideoHeightKey: Int(render.height),
      AVVideoCompressionPropertiesKey: compression,
    ])
    videoInput.expectsMediaDataInRealTime = false
    guard writer.canAdd(videoInput) else { throw MediaError.unreadable("Can't encode this video on this iPhone") }
    writer.add(videoInput)

    var audioInput: AVAssetWriterInput?
    if audioOutput != nil {
      let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 44100,
        AVNumberOfChannelsKey: channels,
        AVEncoderBitRateKey: 128_000,
      ])
      input.expectsMediaDataInRealTime = false
      if writer.canAdd(input) {
        writer.add(input)
        audioInput = input
      }
    }

    self.reader = reader
    self.writer = writer
    if cancelled { return }

    guard writer.startWriting() else {
      throw MediaError.unreadable(writer.error?.localizedDescription ?? "Encode failed")
    }
    guard reader.startReading() else {
      writer.cancelWriting()
      throw MediaError.unreadable(reader.error?.localizedDescription ?? "Couldn't read this video")
    }
    writer.startSession(atSourceTime: range.start)

    let group = DispatchGroup()
    pump(videoOutput, into: videoInput, on: videoQueue, group: group, range: range, reportsProgress: true)
    if let audioOutput, let audioInput {
      pump(audioOutput, into: audioInput, on: audioQueue, group: group, range: range, reportsProgress: false)
    }

    group.notify(queue: work) { [self] in
      if cancelled { return }
      if reader.status == .failed || writer.status == .failed {
        let message = writer.error?.localizedDescription ?? reader.error?.localizedDescription ?? "Encode failed"
        writer.cancelWriting()
        fail(message)
        return
      }
      writer.finishWriting { [self] in
        if cancelled { return }
        if writer.status == .completed {
          finish(["type": "completed", "outputPath": output.path])
        } else {
          fail(writer.error?.localizedDescription ?? "Encode failed")
        }
      }
    }
  }

  /// Copies samples from a reader output into a writer input until either
  /// runs out or the job is cancelled; leaves `group` exactly once.
  private func pump(
    _ output: AVAssetReaderOutput,
    into input: AVAssetWriterInput,
    on queue: DispatchQueue,
    group: DispatchGroup,
    range: CMTimeRange,
    reportsProgress: Bool
  ) {
    group.enter()
    var done = false
    input.requestMediaDataWhenReady(on: queue) { [self] in
      guard !done else { return }
      while input.isReadyForMoreMediaData {
        if cancelled {
          done = true
          group.leave()
          return
        }
        guard let sample = output.copyNextSampleBuffer() else {
          input.markAsFinished()
          done = true
          group.leave()
          return
        }
        if reportsProgress { progress(at: CMSampleBufferGetPresentationTimeStamp(sample), in: range) }
        if !input.append(sample) {
          reader?.cancelReading()
          input.markAsFinished()
          done = true
          group.leave()
          return
        }
      }
    }
  }

  private func progress(at time: CMTime, in range: CMTimeRange) {
    let now = Date()
    guard now.timeIntervalSince(lastProgressAt) >= 0.2 else { return }
    lastProgressAt = now
    let total = CMTimeGetSeconds(range.duration)
    guard total > 0 else { return }
    let p = max(0, min(1, CMTimeGetSeconds(time - range.start) / total))
    emitOnMain(["type": "progress", "progress": p])
  }

  private func fail(_ message: String) {
    try? FileManager.default.removeItem(at: output)
    finish(["type": "error", "message": message])
  }

  /// Sends the job's final event once, unless it was cancelled.
  private func finish(_ event: [String: Any]) {
    lock.lock()
    let send = !finished && !cancelledFlag
    finished = true
    lock.unlock()
    if send { emitOnMain(event) }
  }

  private func emitOnMain(_ event: [String: Any]) {
    if cancelled { return }
    DispatchQueue.main.async { [emit] in emit(event) }
  }

  private func even(_ v: CGFloat) -> CGFloat {
    let i = Int(v.rounded())
    return CGFloat(i - i % 2)
  }
}
