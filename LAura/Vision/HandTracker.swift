import AVFoundation
import Observation
import SwiftUI
import Vision

/// The eyes of L'Aura. A front-camera `AVCaptureSession` feeds frames into a
/// `VNDetectHumanHandPoseRequest`; each result is distilled into a `HandFrame` of up to two
/// `HandReading`s (index tip, palm, spread, pinch), already mirrored so the hand tracks like
/// a reflection. The instrument and canvas read only `frame` — they never see Vision.
///
/// No camera (Simulator, or denied) is a first-class state: `status` reports it and the UI
/// falls back to touch. Nothing here ever crashes when the camera is absent.
@MainActor
@Observable
final class HandTracker: NSObject {
    enum Status: Equatable { case idle, unavailable, denied, ready, failed }

    private(set) var status: Status = .idle
    /// The latest reading, replaced each frame; `[]` when no hands are seen.
    private(set) var frame = HandFrame()
    /// True while a hand is currently detected (drives the calibration prompt).
    var seesHands: Bool { !frame.hands.isEmpty }

    nonisolated let session = AVCaptureSession()
    nonisolated private let videoOutput = AVCaptureVideoDataOutput()
    nonisolated private let queue = DispatchQueue(label: "com.jac.LAura.vision")

    @ObservationIgnored
    nonisolated private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()

    // Smoothing state, keyed by stable hand id.
    @ObservationIgnored private var smoothed: [Int: HandReading] = [:]

    private nonisolated func setStatus(_ s: Status) {
        Task { @MainActor in self.status = s }
    }

    // MARK: - Setup

    /// Ask for camera access and configure the session. On a device without a front camera
    /// (the Simulator), resolves to `.unavailable` and the UI uses touch.
    func prepare() async {
        #if targetEnvironment(simulator)
        status = .unavailable
        return
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            let ok = await AVCaptureDevice.requestAccess(for: .video)
            if !ok { status = .denied; return }
        default:
            status = .denied; return
        }
        configure()
        #endif
    }

    nonisolated private func configure() {
        queue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .vga640x480   // plenty for hand pose; low latency

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                self.setStatus(.failed)
                return
            }
            self.session.addInput(input)

            self.videoOutput.setSampleBufferDelegate(self, queue: self.queue)
            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            if self.session.canAddOutput(self.videoOutput) {
                self.session.addOutput(self.videoOutput)
            }
            if let conn = self.videoOutput.connection(with: .video) {
                if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
                // Mirror handled in coordinate math, not here, so the preview can also mirror.
            }
            self.session.commitConfiguration()
            self.session.startRunning()
            self.setStatus(.ready)
        }
    }

    nonisolated func start() {
        queue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    nonisolated func stop() {
        queue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }
}

// MARK: - Frame processing

extension HandTracker: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput,
                                   didOutput sampleBuffer: CMSampleBuffer,
                                   from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return
        }
        guard let results = request.results, !results.isEmpty else {
            Task { @MainActor in self.publish([]) }
            return
        }

        // Sort hands left→right (in final, mirrored view space) for stable voice ids.
        var raw: [(x: CGFloat, reading: RawHand)] = []
        for obs in results.prefix(2) {
            if let rh = Self.readHand(obs) {
                raw.append((rh.indexTipX, rh))
            }
        }
        raw.sort { $0.x < $1.x }

        var readings: [HandReading] = []
        for (i, item) in raw.enumerated() {
            readings.append(item.reading.toReading(id: i))
        }
        Task { @MainActor in self.publish(readings) }
    }

    /// Smooth and store the frame on the main actor.
    private func publish(_ incoming: [HandReading]) {
        var out: [HandReading] = []
        var seen = Set<Int>()
        for r in incoming {
            seen.insert(r.id)
            if let prev = smoothed[r.id] {
                let a: CGFloat = 0.45   // smoothing toward new
                let merged = HandReading(
                    id: r.id,
                    indexTip: lerp(prev.indexTip, r.indexTip, a),
                    palm: lerp(prev.palm, r.palm, a),
                    spread: prev.spread + (r.spread - prev.spread) * a,
                    pinch: prev.pinch + (r.pinch - prev.pinch) * a,
                    confidence: r.confidence)
                smoothed[r.id] = merged
                out.append(merged)
            } else {
                smoothed[r.id] = r
                out.append(r)
            }
        }
        smoothed = smoothed.filter { seen.contains($0.key) }
        frame = HandFrame(hands: out)
    }

    private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    // MARK: Hand reading from Vision landmarks

    /// Intermediate, view-space hand before id assignment.
    fileprivate struct RawHand {
        let indexTipX: CGFloat
        let indexTip: CGPoint
        let palm: CGPoint
        let spread: CGFloat
        let pinch: CGFloat
        let confidence: CGFloat
        func toReading(id: Int) -> HandReading {
            HandReading(id: id, indexTip: indexTip, palm: palm,
                        spread: spread, pinch: pinch, confidence: confidence)
        }
    }

    /// Convert a Vision observation (origin bottom-left, unmirrored) into view space
    /// (origin top-left, mirrored horizontally so it tracks like a reflection) and derive
    /// spread (mean fingertip distance from palm) and pinch (thumb-index closeness).
    fileprivate nonisolated static func readHand(_ obs: VNHumanHandPoseObservation) -> RawHand? {
        func pt(_ name: VNHumanHandPoseObservation.JointName) -> (CGPoint, CGFloat)? {
            guard let p = try? obs.recognizedPoint(name), p.confidence > 0.2 else { return nil }
            // Mirror x, flip y → top-left origin, reflection.
            return (CGPoint(x: 1 - p.location.x, y: 1 - p.location.y), CGFloat(p.confidence))
        }

        guard let (indexTip, cIdx) = pt(.indexTip) else { return nil }
        let wrist = pt(.wrist)?.0
        let mcpMid = pt(.middleMCP)?.0
        // Palm center: prefer the middle-finger knuckle, else wrist, else index tip.
        let palm = mcpMid ?? wrist ?? indexTip

        // Fingertips for spread.
        let tips: [CGPoint] = [
            pt(.thumbTip)?.0, indexTip, pt(.middleTip)?.0, pt(.ringTip)?.0, pt(.littleTip)?.0
        ].compactMap { $0 }

        // Hand scale: wrist→middle-MCP distance, a size-invariant ruler.
        let handScale: CGFloat = {
            if let w = wrist, let m = mcpMid {
                let d = hypot(w.x - m.x, w.y - m.y)
                return max(0.04, d)
            }
            return 0.12
        }()

        // Spread: mean tip distance from palm, normalized by hand scale, mapped to 0…1.
        var spread: CGFloat = 0.5
        if !tips.isEmpty {
            let mean = tips.map { hypot($0.x - palm.x, $0.y - palm.y) }.reduce(0, +) / CGFloat(tips.count)
            let norm = mean / handScale            // ~1.1 closed … ~2.6 open
            spread = clamp((norm - 1.0) / 1.6, 0, 1)
        }

        // Pinch: thumb-tip ↔ index-tip distance, normalized; 1 = touching.
        var pinch: CGFloat = 0
        if let thumb = pt(.thumbTip)?.0 {
            let d = hypot(thumb.x - indexTip.x, thumb.y - indexTip.y) / handScale
            pinch = clamp(1 - (d / 1.1), 0, 1)     // d≈0 → 1, d≳1.1 → 0
        }

        return RawHand(indexTipX: indexTip.x, indexTip: indexTip, palm: palm,
                       spread: spread, pinch: pinch, confidence: cIdx)
    }
}

@inline(__always) private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
    min(max(v, lo), hi)
}
