import SwiftUI
import DesktopKit

@main
struct DesktopApp: App {
    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
        }
    }
}

/// App-wide dependencies. Swap implementations here when the real
/// rendezvous client and session transport land.
@MainActor
final class AppEnvironment: ObservableObject {
    let config: ServerConfig
    let consoleAPI: ConsoleAPI
    let rendezvous: RendezvousClient
    let audioSession = AudioSessionController()

    init(config: ServerConfig = .production) {
        self.config = config
        self.consoleAPI = ConsoleAPIClient(baseURL: config.consoleAPIBaseURL)
        self.rendezvous = StubRendezvousClient(config: config)
    }

    func makeSessionManager() -> SessionManager {
        SessionManager(rendezvous: rendezvous, transport: PreviewSessionTransport(), isPreview: true)
    }
}

struct RootView: View {
    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        NavigationStack {
            MachineListView(api: environment.consoleAPI)
        }
    }
}
