import CoreMedia
import VideoToolbox

/// Hardware H.264/HEVC encoder tuned for delay: no reordering, no queueing, no periodic keyframes.
final class Encoder {
    struct Failure: Error, CustomStringConvertible { let description: String }
    private var session: VTCompressionSession!
    private let hevc: Bool
    private var sentCSD = false
    /// Called on VideoToolbox's thread, in order.
    var onCSD: ((Data) -> Void)?
    var onFrame: ((UInt64, Data) -> Void)?
    /// The encoder chose to skip this picture, so nothing will be sent for it.
    var onDrop: ((UInt64) -> Void)?

    init(size: Size, fps: Int, hevc: Bool) throws {
        self.hevc = hevc
        let type = hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264
        // Not using EnableLowLatencyRateControl on purpose: on an M1 it was slower at every size tested
        // and topped out near 75 fps at 2560x1600, where the regular mode reaches about 156.
        let status = VTCompressionSessionCreate(allocator: nil, width: Int32(size.w), height: Int32(size.h),
            codecType: type, encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        guard status == noErr else { throw Failure(description: "Video encoder unavailable (\(status))") }
        let props: [(CFString, Any)] = [
            (kVTCompressionPropertyKey_RealTime, true),
            (kVTCompressionPropertyKey_AllowFrameReordering, false),
            (kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, true),
            (kVTCompressionPropertyKey_ProfileLevel, hevc ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_High_AutoLevel),
            (kVTCompressionPropertyKey_ExpectedFrameRate, fps),
            (kVTCompressionPropertyKey_AverageBitRate, Modes.bitrate(size, fps: fps)),
            // Hard cap: at most 20% over target in any 0.1 s, so a busy moment cannot flood the cable.
            (kVTCompressionPropertyKey_DataRateLimits, [Modes.bitrate(size, fps: fps) * 12 / 10 / 8 / 10, 0.1] as [Any]),
            // The cable never loses data, so keyframes are only needed at the start.
            (kVTCompressionPropertyKey_MaxKeyFrameInterval, 1_000_000),
            (kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, 0),
            (kVTCompressionPropertyKey_ColorPrimaries, kCMFormatDescriptionColorPrimaries_ITU_R_709_2),
            (kVTCompressionPropertyKey_TransferFunction, kCMFormatDescriptionTransferFunction_ITU_R_709_2),
            (kVTCompressionPropertyKey_YCbCrMatrix, kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2),
        ]
        for (k, v) in props {
            let r = VTSessionSetProperty(session, key: k, value: v as CFTypeRef)
            if r != noErr { NSLog("encoder: %@ not applied (%d)", k as String, r) }
        }
        VTCompressionSessionPrepareToEncodeFrames(session)
    }

    @discardableResult
    func encode(_ pb: CVPixelBuffer, ptsUs: UInt64) -> OSStatus {
        VTCompressionSessionEncodeFrame(session, imageBuffer: pb,
            presentationTimeStamp: CMTime(value: Int64(ptsUs), timescale: 1_000_000), duration: .invalid,
            frameProperties: nil, infoFlagsOut: nil) { [weak self] st, _, sb in
                guard let self else { return }
                guard st == noErr, let sb, CMSampleBufferGetDataBuffer(sb) != nil else { self.onDrop?(ptsUs); return }
                self.output(sb, ptsUs)
            }
    }

    private func output(_ sb: CMSampleBuffer, _ pts: UInt64) {
        if !sentCSD, let f = CMSampleBufferGetFormatDescription(sb) {
            sentCSD = true
            onCSD?(parameterSets(f))
        }
        guard let bb = CMSampleBufferGetDataBuffer(sb) else { return }
        var d = Data(count: CMBlockBufferGetDataLength(bb))
        let n = d.count
        d.withUnsafeMutableBytes { p in
            _ = CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: n, destination: p.baseAddress!)
            // Replace each 4-byte length with the start code Android decoders expect.
            var i = 0
            while i + 4 <= n {
                let len = Int(UInt32(bigEndian: p.loadUnaligned(fromByteOffset: i, as: UInt32.self)))
                p.storeBytes(of: UInt32(1).bigEndian, toByteOffset: i, as: UInt32.self)
                i += 4 + len
            }
        }
        onFrame?(pts, d)
    }

    private func parameterSets(_ f: CMFormatDescription) -> Data {
        var out = Data(), i = 0, count = 1
        while i < count {
            var p: UnsafePointer<UInt8>?, n = 0
            let r = hevc
                ? CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: i, parameterSetPointerOut: &p, parameterSetSizeOut: &n, parameterSetCountOut: &count, nalUnitHeaderLengthOut: nil)
                : CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, parameterSetIndex: i, parameterSetPointerOut: &p, parameterSetSizeOut: &n, parameterSetCountOut: &count, nalUnitHeaderLengthOut: nil)
            guard r == noErr, let p else { break }
            out.append(contentsOf: [0, 0, 0, 1])
            out.append(p, count: n)
            i += 1
        }
        return out
    }

    func stop() {
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(session)
    }
}
