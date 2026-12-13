#if canImport(Combine)
import Combine
import Foundation

/// Drives one remote session: rendezvous, password, display mode and input.
@MainActor
public final class SessionManager: ObservableObject {
    @Published public private(set) var state: SessionState = .idle
    @Published public private(set) var displayMode: DisplayMode = .allScreens
    @Published public private(set) var keyboard = KeyboardInputModel()

    /// True while the session uses the offline preview transport.
    public let isPreview: Bool

    private let rendezvous: RendezvousClient
    private let transport: SessionTransport
    private var touchMapper = TouchInputMapper()

    public init(rendezvous: RendezvousClient, transport: SessionTransport, isPreview: Bool = false) {
        self.rendezvous = rendezvous
        self.transport = transport
        self.isPreview = isPreview
    }

    public var peerInfo: PeerInfo? {
        if case .connected(_, let info) = state { return info }
        return nil
    }

    public var layout: DisplayLayout { peerInfo?.layout ?? .empty }

    @discardableResult
    func apply(_ event: SessionEvent) -> Bool {
        guard let next = SessionStateMachine.next(state, on: event) else { return false }
        state = next
        return true
    }

    // MARK: Lifecycle

    public func connect(to rawID: String) async {
        let id = PeerID.normalize(rawID)
        guard PeerID.isValid(id) else {
            apply(.failed("Enter a valid remote ID."))
            return
        }
        guard apply(.connect(peerID: id)) else { return }
        do {
            let route = try await rendezvous.requestRoute(to: id)
            try await transport.open(route: route, peerID: id)
            apply(.routeEstablished)
        } catch {
            apply(.failed(Self.message(for: error)))
        }
    }

    public func submitPassword(_ password: String) async {
        guard case .authenticating = state else { return }
        do {
            let info = try await transport.authenticate(password: password)
            if apply(.authSucceeded(info)) {
                let layout = info.layout
                if layout.isMultiMonitor {
                    displayMode = .allScreens
                } else if let id = layout.display(id: info.currentDisplay)?.id ?? layout.primaryDisplayID {
                    displayMode = .single(displayID: id)
                }
            }
        } catch SessionError.wrongPassword {
            apply(.authFailed("Wrong password. Try again."))
            if case .disconnected = state {
                await transport.close()
            }
        } catch {
            apply(.failed(Self.message(for: error)))
        }
    }

    public func disconnect() async {
        await transport.close()
        apply(.disconnected(.userRequested))
    }

    public func reset() {
        apply(.reset)
        displayMode = .allScreens
        keyboard.clearModifiers()
    }

    // MARK: Display mode

    public func setDisplayModeKind(_ kind: DisplayModeKind) {
        switch kind {
        case .allScreens:
            displayMode = .allScreens
        case .singleScreen:
            if case .single = displayMode { return }
            guard let id = preferredDisplayID else { return }
            displayMode = .single(displayID: id)
        }
    }

    public func selectDisplay(_ id: Int) {
        guard layout.display(id: id) != nil else { return }
        displayMode = .single(displayID: id)
    }

    private var preferredDisplayID: Int? {
        if let info = peerInfo, layout.display(id: info.currentDisplay) != nil {
            return info.currentDisplay
        }
        return layout.primaryDisplayID
    }

    // MARK: Input

    public func send(_ events: [InputEvent]) async {
        guard state.isConnected else { return }
        for event in events {
            do {
                try await transport.send(event)
            } catch {
                apply(.failed(Self.message(for: error)))
                return
            }
        }
    }

    public func handleTouch(_ gesture: TouchGesture, mapper: CoordinateMapper) async {
        let events = touchMapper.events(for: gesture, using: mapper)
        await send(events)
    }

    public func typeText(_ text: String) async {
        let events = keyboard.events(forTyped: text)
        await send(events)
    }

    public func press(_ key: SpecialKey) async {
        let events = keyboard.events(for: key)
        await send(events)
    }

    public func toggleModifier(_ modifier: KeyModifiers) {
        keyboard.toggle(modifier)
    }

    // MARK: Errors

    static func message(for error: Error) -> String {
        switch error {
        case SessionError.wrongPassword: return "Wrong password."
        case SessionError.notConnected: return "Not connected."
        case SessionError.timeout: return "The connection timed out."
        case SessionError.notImplemented(let what): return "\(what) is not available yet."
        case RendezvousError.peerOffline: return "That computer is offline."
        case RendezvousError.peerNotFound: return "No computer has that ID."
        case RendezvousError.notImplemented(let what): return "\(what) is not available yet."
        default: return error.localizedDescription
        }
    }
}
#endif
