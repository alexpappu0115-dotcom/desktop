#if canImport(Combine)
import Combine
import Foundation

@MainActor
public final class MachineListViewModel: ObservableObject {
    @Published public private(set) var peers: [Peer] = []
    @Published public var query: String = ""
    @Published public private(set) var isLoading = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var hasLoaded = false

    private let api: ConsoleAPI

    public init(api: ConsoleAPI) {
        self.api = api
    }

    /// Search results, online machines first, then by name.
    public var filteredPeers: [Peer] {
        peers.filter { $0.matches(query) }.sorted { lhs, rhs in
            if lhs.online != rhs.online { return lhs.online }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    public func refreshIfNeeded() async {
        guard !hasLoaded else { return }
        await refresh()
    }

    public func refresh() async {
        isLoading = true
        defer {
            isLoading = false
            hasLoaded = true
        }
        do {
            peers = try await api.fetchPeers()
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    static func message(for error: Error) -> String {
        switch error {
        case ConsoleAPIError.accessRequired:
            return "Sign-in to the console isn't available in this version. Connect by ID instead."
        case ConsoleAPIError.notAuthenticated:
            return "Your console session expired."
        case ConsoleAPIError.notImplemented(let what):
            return "\(what) isn't available yet."
        case ConsoleAPIError.httpStatus(let code):
            return "The console returned an error (\(code))."
        case ConsoleAPIError.decoding:
            return "The console sent a response this app couldn't read."
        default:
            return "Couldn't load machines. Check your connection."
        }
    }
}
#endif
