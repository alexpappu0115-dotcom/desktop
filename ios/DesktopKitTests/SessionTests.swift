import XCTest
@testable import DesktopKit

final class SessionStateMachineTests: XCTestCase {
    let info = PreviewSessionTransport.sampleInfo

    func testHappyPath() {
        var state = SessionState.idle
        state = SessionStateMachine.next(state, on: .connect(peerID: "123456789"))!
        XCTAssertEqual(state, .connecting(peerID: "123456789"))
        state = SessionStateMachine.next(state, on: .routeEstablished)!
        XCTAssertEqual(state, .authenticating(peerID: "123456789", attempt: 1, lastError: nil))
        state = SessionStateMachine.next(state, on: .authSucceeded(info))!
        XCTAssertEqual(state, .connected(peerID: "123456789", info: info))
        state = SessionStateMachine.next(state, on: .disconnected(.remoteClosed))!
        XCTAssertEqual(state, .disconnected(peerID: "123456789", reason: .remoteClosed))
        state = SessionStateMachine.next(state, on: .connect(peerID: "123456789"))!
        XCTAssertEqual(state, .connecting(peerID: "123456789"))
    }

    func testPasswordAttemptsAreLimited() {
        var state = SessionState.authenticating(peerID: "123456789", attempt: 1, lastError: nil)
        state = SessionStateMachine.next(state, on: .authFailed("Wrong"))!
        XCTAssertEqual(state, .authenticating(peerID: "123456789", attempt: 2, lastError: "Wrong"))
        state = SessionStateMachine.next(state, on: .authFailed("Wrong"))!
        XCTAssertEqual(state, .authenticating(peerID: "123456789", attempt: 3, lastError: "Wrong"))
        state = SessionStateMachine.next(state, on: .authFailed("Wrong"))!
        XCTAssertEqual(state, .disconnected(peerID: "123456789", reason: .tooManyPasswordAttempts))
    }

    func testInvalidTransitionsAreRejected() {
        XCTAssertNil(SessionStateMachine.next(.idle, on: .routeEstablished))
        XCTAssertNil(SessionStateMachine.next(.idle, on: .authSucceeded(info)))
        XCTAssertNil(SessionStateMachine.next(.connecting(peerID: "123456789"), on: .authSucceeded(info)))
        XCTAssertNil(SessionStateMachine.next(.connected(peerID: "123456789", info: info), on: .connect(peerID: "987654321")))
        XCTAssertNil(SessionStateMachine.next(.idle, on: .disconnected(.networkLost)))
    }

    func testFailureAndReset() {
        let failed = SessionStateMachine.next(.connected(peerID: "123456789", info: info), on: .failed("boom"))
        XCTAssertEqual(failed, .error("boom"))
        XCTAssertEqual(SessionStateMachine.next(.error("boom"), on: .reset), .idle)
        XCTAssertEqual(SessionStateMachine.next(.error("boom"), on: .connect(peerID: "123456789")), .connecting(peerID: "123456789"))
    }

    func testPeerIDNormalization() {
        XCTAssertEqual(PeerID.normalize(" 123 456-789 "), "123456789")
        XCTAssertTrue(PeerID.isValid("123 456 789"))
        XCTAssertFalse(PeerID.isValid("12345"))
        XCTAssertFalse(PeerID.isValid("1234567!"))
    }
}

struct MockRendezvous: RendezvousClient {
    var error: RendezvousError?
    func registerSelf() async throws {}
    func requestRoute(to peerID: String) async throws -> ConnectionRoute {
        if let error { throw error }
        return .direct(host: "192.0.2.10", port: 21118)
    }
}

final class MockTransport: SessionTransport {
    var password = "correct-horse"
    var info = PreviewSessionTransport.sampleInfo
    private(set) var sent: [InputEvent] = []
    private(set) var isOpen = false
    private(set) var openedRoute: ConnectionRoute?

    func open(route: ConnectionRoute, peerID: String) async throws {
        openedRoute = route
        isOpen = true
    }

    func authenticate(password: String) async throws -> PeerInfo {
        guard password == self.password else { throw SessionError.wrongPassword }
        return info
    }

    func send(_ event: InputEvent) async throws {
        sent.append(event)
    }

    func close() async {
        isOpen = false
    }
}

@MainActor
final class SessionManagerTests: XCTestCase {
    func testConnectAuthenticateAndDisplayModes() async {
        let transport = MockTransport()
        let manager = SessionManager(rendezvous: MockRendezvous(), transport: transport)
        await manager.connect(to: "123 456 789")
        XCTAssertEqual(manager.state, .authenticating(peerID: "123456789", attempt: 1, lastError: nil))
        XCTAssertEqual(transport.openedRoute, .direct(host: "192.0.2.10", port: 21118))

        await manager.submitPassword("wrong")
        guard case .authenticating(_, 2, .some(_)) = manager.state else {
            return XCTFail("Expected a second attempt, got \(manager.state)")
        }

        await manager.submitPassword("correct-horse")
        XCTAssertTrue(manager.state.isConnected)
        XCTAssertEqual(manager.displayMode, .allScreens, "multi-monitor hosts open in All screens")

        manager.setDisplayModeKind(.singleScreen)
        XCTAssertEqual(manager.displayMode, .single(displayID: 0), "host's current display")
        manager.selectDisplay(1)
        XCTAssertEqual(manager.displayMode, .single(displayID: 1))
        manager.selectDisplay(99)
        XCTAssertEqual(manager.displayMode, .single(displayID: 1), "unknown display is ignored")
        manager.setDisplayModeKind(.allScreens)
        XCTAssertEqual(manager.displayMode, .allScreens)
    }

    func testSingleMonitorHostOpensInSingleScreen() async {
        let transport = MockTransport()
        transport.info.displays = [DisplayInfo(id: 3, x: 0, y: 0, width: 1920, height: 1080)]
        transport.info.currentDisplay = 3
        let manager = SessionManager(rendezvous: MockRendezvous(), transport: transport)
        await manager.connect(to: "123456789")
        await manager.submitPassword("correct-horse")
        XCTAssertEqual(manager.displayMode, .single(displayID: 3))
    }

    func testInputIsSentOnlyWhenConnected() async {
        let transport = MockTransport()
        let manager = SessionManager(rendezvous: MockRendezvous(), transport: transport)
        await manager.send([.text("early")])
        XCTAssertTrue(transport.sent.isEmpty)

        await manager.connect(to: "123456789")
        await manager.submitPassword("correct-horse")
        let m = mapper(manager.layout, manager.displayMode, 1120, 360)
        await manager.handleTouch(.tap(RemotePoint(x: 600, y: 100)), mapper: m)
        XCTAssertEqual(transport.sent, [
            .mouseMove(x: 480, y: 400),
            .mouseDown(button: .left, x: 480, y: 400),
            .mouseUp(button: .left, x: 480, y: 400)
        ])

        manager.toggleModifier(.control)
        await manager.typeText("a")
        XCTAssertEqual(transport.sent.last, .key(KeyEvent(code: .character("a"), isDown: false, modifiers: .control)))
    }

    func testRendezvousFailureIsReported() async {
        let manager = SessionManager(rendezvous: MockRendezvous(error: .peerOffline), transport: MockTransport())
        await manager.connect(to: "123456789")
        XCTAssertEqual(manager.state, .error("That computer is offline."))
    }

    func testInvalidIDIsRejected() async {
        let manager = SessionManager(rendezvous: MockRendezvous(), transport: MockTransport())
        await manager.connect(to: "12")
        XCTAssertEqual(manager.state, .error("Enter a valid remote ID."))
    }

    func testDisconnectClosesTransport() async {
        let transport = MockTransport()
        let manager = SessionManager(rendezvous: MockRendezvous(), transport: transport)
        await manager.connect(to: "123456789")
        await manager.submitPassword("correct-horse")
        await manager.disconnect()
        XCTAssertFalse(transport.isOpen)
        XCTAssertEqual(manager.state, .disconnected(peerID: "123456789", reason: .userRequested))
        manager.reset()
        XCTAssertEqual(manager.state, .idle)
    }

    func testPreviewTransportNeedsPassword() async throws {
        let transport = PreviewSessionTransport()
        try await transport.open(route: .relay(host: "relay.example.test", port: 1, uuid: "u"), peerID: "123456789")
        do {
            _ = try await transport.authenticate(password: "")
            XCTFail("Expected wrongPassword")
        } catch SessionError.wrongPassword {
            // expected
        }
        let info = try await transport.authenticate(password: "anything")
        XCTAssertTrue(info.layout.isMultiMonitor)
    }

    func testStubRendezvousUsesRelayFromConfig() async throws {
        let client = StubRendezvousClient(config: .production)
        let route = try await client.requestRoute(to: "123456789")
        guard case .relay(let host, let port, let uuid) = route else { return XCTFail("Expected relay") }
        XCTAssertEqual(host, "159.89.36.32")
        XCTAssertEqual(port, 50485)
        XCTAssertFalse(uuid.isEmpty)
    }

    func testMediaStubsAreUnavailable() async {
        let camera = StubCameraRedirection()
        XCTAssertEqual(camera.state, .unavailable)
        do {
            try await camera.start()
            XCTFail("Expected notImplemented")
        } catch {
            XCTAssertEqual(error as? SessionError, .notImplemented("Camera redirection"))
        }
        XCTAssertEqual(StubMicrophoneRedirection().state, .unavailable)
    }
}
