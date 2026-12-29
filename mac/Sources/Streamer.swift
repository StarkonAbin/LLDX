import CoreMedia
import Foundation
import ScreenCaptureKit

struct Stats { var fps = 0; var averageMs = 0.0; var worstMs = 0.0; var mbps = 0.0; var drops = 0; var captured = 0; var waited = 0 }

/// Screen capture -> encoder -> client, never letting more than a few frames queue up.
final class Streamer: NSObject, SCStreamOutput, SCStreamDelegate {
    private let client: Client
    private let encoder: Encoder
    private let fps: Int
    private let q = DispatchQueue(label: "cabledisplay.stream", qos: .userInteractive)
    private lazy var maxInFlight = Streamer.debug("inFlight") ?? max(3, fps / 24) // About 40-50 ms of pictures
    private var stream: SCStream?
    private var timer: DispatchSourceTimer?
    private var stopped = false

    private var last: CVPixelBuffer?
    private var dirty = false
    private var repeats = 0
    private var lastPts: UInt64 = 0
    private var inFlight: [UInt64] = []
    private var samples: [Double] = []
    private var bytes = 0
    private var drops = 0, captured = 0, waited = 0
    /// Hidden switches for measuring: defaults write app.cabledisplay.mac debug.NAME VALUE
    private static func debug(_ name: String) -> Int? { UserDefaults.standard.object(forKey: "debug." + name) as? Int }
    private var statsAt = Streamer.now()

    var onStats: ((Stats) -> Void)?
    var onError: ((String) -> Void)?

    static func now() -> UInt64 { UInt64(CMClockGetTime(CMClockGetHostTimeClock()).seconds * 1_000_000) }

    init(client: Client, size: Size, fps: Int, hevc: Bool) throws {
        self.client = client
        self.fps = fps
        encoder = try Encoder(size: size, fps: fps, hevc: hevc)
        super.init()
        let cfg: [String: Any] = ["codec": hevc ? "video/hevc" : "video/avc", "w": size.w, "h": size.h, "fps": fps]
        client.send(.config, try JSONSerialization.data(withJSONObject: cfg))
        encoder.onCSD = { [client] in client.send(.csd, $0) }
        encoder.onFrame = { [weak self, client] pts, d in
            var m = withUnsafeBytes(of: pts.bigEndian) { Data($0) }
            m.append(d)
            client.send(.video, m)
            self?.q.async { self?.bytes += d.count }
        }
        encoder.onDrop = { [weak self] pts in self?.q.async { self?.inFlight.removeAll { $0 == pts }; self?.drops += 1 } }
        client.onAck = { [weak self] pts in self?.q.async { self?.acked(pts) } }
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    /// Start capturing a display. `size` must match the encoder size.
    /// `ownRate`: the display already refreshes at the stream's rate, so take every picture. Limiting it
    /// a second time would drop pictures that arrive slightly early.
    func capture(displayID: CGDirectDisplayID, size: Size, ownRate: Bool) async throws {
        var display: SCDisplay?
        for _ in 0..<30 { // A new virtual display takes a moment to appear.
            display = try await SCShareableContent.current.displays.first { $0.displayID == displayID }
            if display != nil { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard let display else { throw Encoder.Failure(description: "The display did not appear") }
        let c = SCStreamConfiguration()
        c.width = size.w
        c.height = size.h
        c.minimumFrameInterval = ownRate ? .zero : CMTime(value: 1, timescale: CMTimeScale(fps))
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        c.queueDepth = Streamer.debug("queueDepth") ?? 5
        if let ms = Streamer.debug("intervalUs") { c.minimumFrameInterval = CMTime(value: Int64(ms), timescale: 1_000_000) }
        c.showsCursor = true
        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: c, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
        try await s.startCapture()
        let late = q.sync { () -> Bool in stream = s; return stopped }
        if late { try? await s.stopCapture() }
    }

    func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pb = CMSampleBufferGetImageBuffer(sb),
              let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        submit(pb, ptsUs: UInt64(max(0, sb.presentationTimeStamp.seconds) * 1_000_000))
    }

    func stream(_ s: SCStream, didStopWithError e: Error) { onError?(e.localizedDescription) }

    /// Entry point for every new picture. Runs on `q`.
    func submit(_ pb: CVPixelBuffer, ptsUs: UInt64) {
        captured += 1
        if dirty { waited += 1 } // The previous picture was never sent
        last = pb
        dirty = true
        repeats = 0
        flush(ptsUs)
    }
    func submitAsync(_ pb: CVPixelBuffer) { let t = Streamer.now(); q.async { self.submit(pb, ptsUs: t) } }

    private func flush(_ pts: UInt64) {
        guard dirty, !stopped, let pb = last else { return }
        // If the tablet falls behind, skip pictures before encoding: the stream stays valid and delay stays low.
        if inFlight.count >= maxInFlight {
            guard Streamer.now() > lastPts + 500_000 else { return }
            inFlight.removeAll()
        }
        dirty = false
        lastPts = max(pts, lastPts + 1)
        inFlight.append(lastPts)
        if encoder.encode(pb, ptsUs: lastPts) != noErr { inFlight.removeLast() }
    }

    private func acked(_ pts: UInt64) {
        inFlight.removeAll { $0 <= pts }
        let n = Streamer.now()
        if n > pts { samples.append(Double(n - pts) / 1000) }
        flush(n)
    }

    private func tick() {
        let n = Streamer.now()
        flush(n)
        // Some decoders hold the final picture until another arrives, so repeat it when the screen goes still.
        if !dirty, last != nil, repeats < 3, n > lastPts + 40_000 { repeats += 1; dirty = true; flush(n) }
        if n > statsAt + 1_000_000 {
            let sec = Double(n - statsAt) / 1_000_000
            var s = Stats()
            s.fps = Int((Double(samples.count) / sec).rounded())
            s.averageMs = samples.isEmpty ? 0 : samples.reduce(0, +) / Double(samples.count)
            s.worstMs = samples.max() ?? 0
            s.mbps = Double(bytes) * 8 / sec / 1_000_000
            samples.removeAll(keepingCapacity: true); bytes = 0; statsAt = n; s.drops = drops; drops = 0
            s.captured = captured; captured = 0; s.waited = waited; waited = 0
            if Streamer.debug("stats") == 1 { NSLog("LLDX stats: captured %d, replaced %d, encoder skipped %d, decoded %d, %.1f ms, worst %.1f", s.captured, s.waited, s.drops, s.fps, s.averageMs, s.worstMs) }
            onStats?(s)
        }
    }

    func stop() {
        let s: SCStream? = q.sync {
            guard !stopped else { return nil }
            stopped = true
            timer?.cancel()
            last = nil
            encoder.stop()
            return stream
        }
        client.onAck = nil
        if let s { Task { try? await s.stopCapture() } }
    }
}
