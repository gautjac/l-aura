import AVFoundation
import Observation
import Photos
import QuartzCore
import UIKit

/// Captures a short performance as a shareable clip: the live audio (tapped straight off the
/// synth's main mixer, so the file is exactly what was heard) muxed with the aura canvas
/// (snapshots fed in as video frames). Writes an .mov, then offers it to the photo library.
///
/// The canvas drives the video side by calling `appendCanvas(_:)` with a freshly rendered
/// frame each display tick; the audio side is automatic via the installed tap.
@MainActor
@Observable
final class Recorder {
    enum State: Equatable { case idle, recording, finishing, saved, failed }

    private(set) var state: State = .idle
    private(set) var elapsed: TimeInterval = 0
    private(set) var message: String?
    private(set) var lastURL: URL?

    var isRecording: Bool { state == .recording }

    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var startTime: CFTimeInterval = 0
    private var sessionStarted = false
    private var videoSize: CGSize = .zero
    private var tappedNode: AVAudioNode?
    private var audioFormat: AVAudioFormat?

    private let lock = NSLock()

    enum RecError: Error { case setup }

    // MARK: - Start

    /// Begin recording. `size` is the canvas pixel size; `tap` is the synth mixer node whose
    /// output we record. Returns false if setup failed (recording is best-effort).
    @discardableResult
    func start(size: CGSize, tap: AVAudioNode?) -> Bool {
        guard state != .recording else { return false }
        let w = max(2, Int(size.width.rounded(.down) / 2) * 2)   // even dims for H.264
        let h = max(2, Int(size.height.rounded(.down) / 2) * 2)
        videoSize = CGSize(width: w, height: h)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("aura-\(Int(Date().timeIntervalSince1970)).mov")
        try? FileManager.default.removeItem(at: url)

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else {
            state = .failed; message = L("Échec de la prise.", "Recording failed.")
            return false
        }

        // Video input.
        let vSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h
        ]
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: vSettings)
        vInput.expectsMediaDataInRealTime = true
        let adaptorAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: vInput, sourcePixelBufferAttributes: adaptorAttrs)
        if writer.canAdd(vInput) { writer.add(vInput) }

        // Audio input — only if we have a tap node.
        var aInput: AVAssetWriterInput?
        if let tap {
            let fmt = tap.outputFormat(forBus: 0)
            audioFormat = fmt
            let aSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: min(2, Int(fmt.channelCount)),
                AVSampleRateKey: fmt.sampleRate,
                AVEncoderBitRateKey: 128_000
            ]
            let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: aSettings)
            ai.expectsMediaDataInRealTime = true
            if writer.canAdd(ai) { writer.add(ai); aInput = ai }
        }

        guard writer.startWriting() else {
            state = .failed; message = L("Échec de la prise.", "Recording failed.")
            return false
        }

        self.writer = writer
        self.videoInput = vInput
        self.audioInput = aInput
        self.pixelAdaptor = adaptor
        self.sessionStarted = false
        self.startTime = CACurrentMediaTime()
        self.elapsed = 0
        self.message = nil

        // Install the audio tap.
        if let tap, let aInput {
            tappedNode = tap
            tap.installTap(onBus: 0, bufferSize: 2048, format: audioFormat) { [weak self] buffer, time in
                self?.appendAudio(buffer, time: time, input: aInput)
            }
        }

        state = .recording
        Log.capture.info("recording started \(w)x\(h)")
        return true
    }

    // MARK: - Append video

    /// Feed one rendered canvas frame. Called each display tick by the canvas while recording.
    func appendCanvas(_ image: CGImage) {
        lock.lock(); defer { lock.unlock() }
        guard state == .recording, let writer, let adaptor = pixelAdaptor,
              let vInput = videoInput else { return }
        let t = CACurrentMediaTime() - startTime
        if !sessionStarted {
            writer.startSession(atSourceTime: CMTime(seconds: 0, preferredTimescale: 600))
            sessionStarted = true
        }
        guard vInput.isReadyForMoreMediaData else { return }
        guard let pool = adaptor.pixelBufferPool else { return }
        var pbOut: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut)
        guard let pb = pbOut else { return }
        CVPixelBufferLockBaseAddress(pb, [])
        if let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: Int(videoSize.width), height: Int(videoSize.height),
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) {
            ctx.draw(image, in: CGRect(origin: .zero, size: videoSize))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])
        let pts = CMTime(seconds: max(0, t), preferredTimescale: 600)
        adaptor.append(pb, withPresentationTime: pts)
        Task { @MainActor in self.elapsed = t }
    }

    // MARK: - Append audio (audio-thread callback)

    nonisolated private func appendAudio(_ buffer: AVAudioPCMBuffer, time: AVAudioTime,
                                         input: AVAssetWriterInput) {
        // Convert PCM buffer → CMSampleBuffer and append on the writer's terms.
        guard input.isReadyForMoreMediaData else { return }
        guard let sampleBuffer = Recorder.makeSampleBuffer(from: buffer) else { return }
        input.append(sampleBuffer)
    }

    /// Build a CMSampleBuffer from an AVAudioPCMBuffer (float, deinterleaved or interleaved).
    nonisolated private static func makeSampleBuffer(from pcm: AVAudioPCMBuffer) -> CMSampleBuffer? {
        let asbd = pcm.format.streamDescription
        var formatDesc: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, asbd: asbd,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &formatDesc) == noErr,
            let fd = formatDesc else { return nil }

        let frames = CMItemCount(pcm.frameLength)
        guard frames > 0 else { return nil }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(pcm.format.sampleRate)),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid)

        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreate(
            allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: fd,
            sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer) == noErr, let sb = sampleBuffer else { return nil }

        guard CMSampleBufferSetDataBufferFromAudioBufferList(
            sb, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, bufferList: pcm.mutableAudioBufferList) == noErr else { return nil }
        return sb
    }

    // MARK: - Finish

    func finish() {
        guard state == .recording else { return }
        state = .finishing
        if let node = tappedNode { node.removeTap(onBus: 0); tappedNode = nil }
        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        guard let writer else { state = .idle; return }
        let url = writer.outputURL
        // `writer` stays referenced through `self.writer`; the completion hops to the main
        // actor and reads the (now-final) status from there, so nothing non-Sendable crosses
        // the boundary.
        writer.finishWriting { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let ok = self.writer?.status == .completed
                if ok {
                    self.lastURL = url
                    self.save(url)
                } else {
                    self.state = .failed
                    self.message = L("Échec de l'écriture.", "Write failed.")
                }
                self.writer = nil
            }
        }
    }

    func cancel() {
        if let node = tappedNode { node.removeTap(onBus: 0); tappedNode = nil }
        writer?.cancelWriting()
        writer = nil
        state = .idle
    }

    private func save(_ url: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { auth in
            guard auth == .authorized || auth == .limited else {
                Task { @MainActor in
                    self.state = .saved
                    self.message = L("Prise gardée localement (accès photothèque refusé).",
                                     "Saved locally (photo access denied).")
                }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { ok, _ in
                Task { @MainActor in
                    self.state = .saved
                    self.message = ok
                        ? L("Prise enregistrée dans la photothèque.", "Saved to your library.")
                        : L("Échec de l'enregistrement.", "Save failed.")
                }
            }
        }
    }
}
