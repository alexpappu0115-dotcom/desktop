import Foundation

public enum SessionError: Error, Equatable, Sendable {
    case wrongPassword
    case notConnected
    case timeout
    case notImplemented(String)
}

/// The encrypted peer-to-peer (or relayed) channel to a host.
///
/// TODO: real implementation.
/// 1. Open TCP to the route (direct address or relay with the rendezvous UUID).
/// 2. Key exchange: verify the host's signed public key, then switch to
///    symmetric encryption for the rest of the session.
/// 3. Send LoginRequest with the hashed password (salt + challenge from the
///    host's Hash message); receive LoginResponse with PeerInfo.
/// 4. Stream VideoFrame messages to a VideoFrameDecoder per display, and
///    send MouseEvent / KeyEvent messages for InputEvent values.
public protocol SessionTransport: AnyObject {
    func open(route: ConnectionRoute, peerID: String) async throws
    func authenticate(password: String) async throws -> PeerInfo
    func send(_ event: InputEvent) async throws
    func close() async
}

/// Offline stand-in used until the real transport exists. It accepts any
/// non-empty password and reports a two-monitor host so the UI, layout
/// and input pipeline can be exercised end to end. No network traffic.
public final class PreviewSessionTransport: SessionTransport {
    public private(set) var sentEvents: [InputEvent] = []
    public private(set) var isOpen = false
    public let info: PeerInfo

    public init(info: PeerInfo = PreviewSessionTransport.sampleInfo) {
        self.info = info
    }

    public static let sampleInfo = PeerInfo(
        username: "preview",
        hostname: "preview-host",
        platform: .windows,
        displays: [
            DisplayInfo(id: 0, name: "Main display", x: 0, y: 0, width: 2560, height: 1440, scale: 1),
            DisplayInfo(id: 1, name: "Left display", x: -1920, y: 180, width: 1920, height: 1080, scale: 1)
        ],
        currentDisplay: 0
    )

    public func open(route: ConnectionRoute, peerID: String) async throws {
        isOpen = true
    }

    public func authenticate(password: String) async throws -> PeerInfo {
        guard isOpen else { throw SessionError.notConnected }
        guard !password.isEmpty else { throw SessionError.wrongPassword }
        return info
    }

    public func send(_ event: InputEvent) async throws {
        guard isOpen else { throw SessionError.notConnected }
        sentEvents.append(event)
    }

    public func close() async {
        isOpen = false
    }
}
