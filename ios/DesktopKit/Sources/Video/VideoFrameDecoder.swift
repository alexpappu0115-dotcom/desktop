import Foundation
#if canImport(CoreVideo)
import CoreVideo
#endif

public enum VideoCodec: String, CaseIterable, Sendable {
    case h264, h265, vp8, vp9, av1
}

/// One compressed frame for one display, as received from the host.
public struct EncodedVideoFrame: Sendable {
    public var displayID: Int
    public var codec: VideoCodec
    public var data: Data
    public var isKeyframe: Bool
    public var timestampMs: Int64

    public init(displayID: Int, codec: VideoCodec, data: Data, isKeyframe: Bool, timestampMs: Int64) {
        self.displayID = displayID
        self.codec = codec
        self.data = data
        self.isKeyframe = isKeyframe
        self.timestampMs = timestampMs
    }
}

/// A decoded frame ready for display.
public struct DecodedVideoFrame {
    public var displayID: Int
    public var width: Int
    public var height: Int
    #if canImport(CoreVideo)
    public var pixelBuffer: CVPixelBuffer?
    #endif
}

/// Decodes one display's video stream. One instance per display.
public protocol VideoFrameDecoder: AnyObject {
    var supportedCodecs: Set<VideoCodec> { get }
    func decode(_ frame: EncodedVideoFrame) throws -> DecodedVideoFrame?
    func reset()
}

/// Hardware decoder placeholder.
///
/// TODO:
/// - H.264 / H.265: parse SPS/PPS(/VPS) from Annex B keyframes, build a
///   CMVideoFormatDescription, create a VTDecompressionSession, convert
///   Annex B to AVCC length prefixes, and decode into CVPixelBuffers.
/// - VP9 / VP8 / AV1: not exposed through VideoToolbox on all iOS devices;
///   ask the host for H.264 when negotiating, or add a software decoder.
/// - Hand frames to RemoteScreenView via a Metal texture cache.
public final class VideoToolboxDecoder: VideoFrameDecoder {
    public let supportedCodecs: Set<VideoCodec> = [.h264, .h265]

    public init() {}

    public func decode(_ frame: EncodedVideoFrame) throws -> DecodedVideoFrame? {
        throw SessionError.notImplemented("Video decoding")
    }

    public func reset() {}
}
