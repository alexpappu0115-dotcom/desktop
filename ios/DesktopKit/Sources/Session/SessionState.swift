import Foundation

/// What the host tells the client after a successful login.
public struct PeerInfo: Equatable, Sendable {
    public var username: String
    public var hostname: String
    public var platform: PeerPlatform
    public var displays: [DisplayInfo]
    /// Display the host currently streams by default.
    public var currentDisplay: Int

    public init(username: String, hostname: String, platform: PeerPlatform,
                displays: [DisplayInfo], currentDisplay: Int) {
        self.username = username
        self.hostname = hostname
        self.platform = platform
        self.displays = displays
        self.currentDisplay = currentDisplay
    }

    public var layout: DisplayLayout { DisplayLayout(displays: displays) }
}

public enum DisconnectReason: Equatable, Sendable {
    case userRequested
    case remoteClosed
    case networkLost
    case tooManyPasswordAttempts

    public var message: String {
        switch self {
        case .userRequested: return "You ended the session."
        case .remoteClosed: return "The remote computer closed the session."
        case .networkLost: return "The connection was lost."
        case .tooManyPasswordAttempts: return "Too many wrong passwords. Try again later."
        }
    }
}

public enum SessionState: Equatable, Sendable {
    case idle
    case connecting(peerID: String)
    /// Waiting for the user to enter the remote password.
    case authenticating(peerID: String, attempt: Int, lastError: String?)
    case connected(peerID: String, info: PeerInfo)
    case disconnected(peerID: String, reason: DisconnectReason)
    case error(String)

    public var peerID: String? {
        switch self {
        case .idle, .error: return nil
        case .connecting(let id), .authenticating(let id, _, _),
             .connected(let id, _), .disconnected(let id, _):
            return id
        }
    }

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

public enum SessionEvent: Equatable, Sendable {
    case connect(peerID: String)
    /// A route to the host is open and it asked for a password.
    case routeEstablished
    case authSucceeded(PeerInfo)
    case authFailed(String)
    case disconnected(DisconnectReason)
    case failed(String)
    case reset
}

/// Pure transition function for the session lifecycle.
///
/// idle -> connecting -> authenticating -> connected -> disconnected,
/// with error reachable from anywhere and reset returning to idle.
/// Transitions not listed are rejected (nil).
public enum SessionStateMachine {
    public static let maxPasswordAttempts = 3

    public static func next(_ state: SessionState, on event: SessionEvent) -> SessionState? {
        switch (state, event) {
        case (.idle, .connect(let id)),
             (.disconnected, .connect(let id)),
             (.error, .connect(let id)):
            return .connecting(peerID: id)

        case (.connecting(let id), .routeEstablished):
            return .authenticating(peerID: id, attempt: 1, lastError: nil)

        case (.authenticating(let id, _, _), .authSucceeded(let info)):
            return .connected(peerID: id, info: info)

        case (.authenticating(let id, let attempt, _), .authFailed(let message)):
            if attempt >= maxPasswordAttempts {
                return .disconnected(peerID: id, reason: .tooManyPasswordAttempts)
            }
            return .authenticating(peerID: id, attempt: attempt + 1, lastError: message)

        case (.connecting(let id), .disconnected(let reason)),
             (.authenticating(let id, _, _), .disconnected(let reason)),
             (.connected(let id, _), .disconnected(let reason)):
            return .disconnected(peerID: id, reason: reason)

        case (_, .failed(let message)):
            return .error(message)

        case (_, .reset):
            return .idle

        default:
            return nil
        }
    }
}
