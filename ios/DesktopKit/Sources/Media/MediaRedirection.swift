import Foundation

public enum RedirectionState: Equatable, Sendable {
    case unavailable
    case idle
    case running
}

/// Sends this device's camera to the remote computer.
///
/// TODO: capture with AVCaptureSession, encode with VTCompressionSession
/// (H.264), and stream over the session transport. Requires the camera
/// usage description in Info.plist and a host-side virtual camera.
public protocol CameraRedirection: AnyObject {
    var state: RedirectionState { get }
    func start() async throws
    func stop()
}

/// Sends this device's microphone to the remote computer.
///
/// TODO: capture with AVAudioEngine, encode with Opus, stream over the
/// session transport. Requires the microphone usage description and an
/// AudioSessionController configured for play-and-record.
public protocol MicrophoneRedirection: AnyObject {
    var state: RedirectionState { get }
    func start() async throws
    func stop()
}

public final class StubCameraRedirection: CameraRedirection {
    public private(set) var state: RedirectionState = .unavailable
    public init() {}
    public func start() async throws { throw SessionError.notImplemented("Camera redirection") }
    public func stop() {}
}

public final class StubMicrophoneRedirection: MicrophoneRedirection {
    public private(set) var state: RedirectionState = .unavailable
    public init() {}
    public func start() async throws { throw SessionError.notImplemented("Microphone redirection") }
    public func stop() {}
}

/// Owns the app's audio session so remote sound keeps playing in the background.
///
/// TODO:
/// - configureForRemoteAudio(): AVAudioSession.sharedInstance()
///   .setCategory(.playback, mode: .default, options: [.mixWithOthers]) then
///   setActive(true). Switch to .playAndRecord with .voiceChat when the
///   microphone is redirected.
/// - Observe interruption and route-change notifications and resume playback.
/// - Deactivate when the session ends so other apps get audio back.
public final class AudioSessionController {
    public private(set) var isConfigured = false

    public init() {}

    public func configureForRemoteAudio() throws {
        // Intentionally not implemented yet.
    }

    public func deactivate() {
        isConfigured = false
    }
}
