import SwiftUI
import DesktopKit

struct SessionTarget: Identifiable, Hashable {
    let peerID: String
    let title: String
    var id: String { peerID }
}

struct MachineListView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel: MachineListViewModel
    @State private var connectID = ""
    @State private var activeSession: SessionTarget?
    @State private var showSettings = false

    init(api: ConsoleAPI) {
        _viewModel = StateObject(wrappedValue: MachineListViewModel(api: api))
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Remote ID", text: $connectID)
                        .keyboardType(.numberPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospacedDigit())
                        .onSubmit(connectByID)
                    Button("Connect", action: connectByID)
                        .buttonStyle(.borderedProminent)
                        .disabled(!PeerID.isValid(connectID))
                }
            } header: {
                Text("Connect by ID")
            }

            Section {
                if let message = viewModel.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                if viewModel.isLoading && viewModel.peers.isEmpty {
                    HStack {
                        ProgressView()
                        Text("Loading machines…").foregroundStyle(.secondary)
                    }
                } else if viewModel.filteredPeers.isEmpty && viewModel.errorMessage == nil {
                    Text(viewModel.query.isEmpty ? "No machines yet." : "No machines match your search.")
                        .foregroundStyle(.secondary)
                }
                ForEach(viewModel.filteredPeers) { peer in
                    Button {
                        activeSession = SessionTarget(peerID: peer.id, title: peer.displayName)
                    } label: {
                        MachineRow(peer: peer)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Machines")
            }
        }
        .navigationTitle("desktop")
        .searchable(text: $viewModel.query, prompt: "Search machines")
        .refreshable { await viewModel.refresh() }
        .task { await viewModel.refreshIfNeeded() }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView(config: environment.config)
            }
        }
        .fullScreenCover(item: $activeSession) { target in
            SessionView(target: target, manager: environment.makeSessionManager())
        }
    }

    private func connectByID() {
        guard PeerID.isValid(connectID) else { return }
        let id = PeerID.normalize(connectID)
        activeSession = SessionTarget(peerID: id, title: id)
    }
}

struct MachineRow: View {
    let peer: Peer

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: peer.platform.symbolName)
                .font(.title2)
                .frame(width: 36)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(peer.displayName).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Circle()
                .fill(peer.online ? Color.green : Color.gray.opacity(0.5))
                .frame(width: 10, height: 10)
                .accessibilityLabel(peer.online ? "Online" : "Offline")
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        var parts = [peer.id]
        if let host = peer.hostname, !host.isEmpty, host != peer.displayName { parts.append(host) }
        parts.append(peer.platform.title)
        return parts.joined(separator: " · ")
    }
}
