import SwiftUI
import DesktopKit

struct SessionView: View {
    let target: SessionTarget
    @StateObject private var manager: SessionManager
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var keyboardActive = false

    init(target: SessionTarget, manager: SessionManager) {
        self.target = target
        _manager = StateObject(wrappedValue: manager)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(target.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Close") {
                            Task {
                                await manager.disconnect()
                                dismiss()
                            }
                        }
                    }
                    if manager.state.isConnected {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button {
                                keyboardActive.toggle()
                            } label: {
                                Image(systemName: keyboardActive ? "keyboard.chevron.compact.down" : "keyboard")
                            }
                            .accessibilityLabel(keyboardActive ? "Hide keyboard" : "Show keyboard")
                        }
                    }
                }
        }
        .task { await manager.connect(to: target.peerID) }
    }

    @ViewBuilder
    private var content: some View {
        switch manager.state {
        case .idle, .connecting:
            ProgressView("Connecting…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .authenticating(_, let attempt, let lastError):
            PasswordPromptView(password: $password, attempt: attempt, lastError: lastError) {
                let entered = password
                password = ""
                Task { await manager.submitPassword(entered) }
            }
        case .connected(_, let info):
            connectedView(info)
        case .disconnected(_, let reason):
            statusView(systemImage: "bolt.horizontal.circle", message: reason.message)
        case .error(let message):
            statusView(systemImage: "exclamationmark.triangle", message: message)
        }
    }

    private func connectedView(_ info: PeerInfo) -> some View {
        VStack(spacing: 0) {
            if manager.isPreview {
                Text("Preview: live screens aren't streamed in this version.")
                    .font(.footnote)
                    .padding(6)
                    .frame(maxWidth: .infinity)
                    .background(Color.yellow.opacity(0.25))
            }
            DisplayModeBar(manager: manager)
            ZStack(alignment: .bottom) {
                RemoteScreenView(layout: info.layout, mode: manager.displayMode) { gesture, mapper in
                    Task { await manager.handleTouch(gesture, mapper: mapper) }
                }
                KeyCaptureView(isActive: $keyboardActive,
                               onText: { text in Task { await manager.typeText(text) } },
                               onBackspace: { Task { await manager.press(.backspace) } })
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                if keyboardActive {
                    ModifierBar(manager: manager)
                }
            }
        }
    }

    private func statusView(systemImage: String, message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: systemImage).font(.largeTitle).foregroundStyle(.secondary)
            Text(message).multilineTextAlignment(.center)
            Button("Reconnect") {
                manager.reset()
                Task { await manager.connect(to: target.peerID) }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PasswordPromptView: View {
    @Binding var password: String
    let attempt: Int
    let lastError: String?
    let onSubmit: () -> Void

    var body: some View {
        Form {
            Section {
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .onSubmit(onSubmit)
                Button("Connect", action: onSubmit)
                    .disabled(password.isEmpty)
            } header: {
                Text("Remote password")
            } footer: {
                if let lastError {
                    Text("\(lastError) Attempt \(attempt) of \(SessionStateMachine.maxPasswordAttempts).")
                        .foregroundStyle(.red)
                } else {
                    Text("Enter the password shown on the remote computer.")
                }
            }
        }
    }
}

/// The All screens / Single screen toggle and the screen picker.
struct DisplayModeBar: View {
    @ObservedObject var manager: SessionManager

    var body: some View {
        HStack {
            Picker("View", selection: Binding(
                get: { manager.displayMode.kind },
                set: { manager.setDisplayModeKind($0) }
            )) {
                ForEach(DisplayModeKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!manager.layout.isMultiMonitor)

            if case .single(let selected) = manager.displayMode, manager.layout.isMultiMonitor {
                Menu {
                    ForEach(manager.layout.orderedDisplays) { display in
                        Button {
                            manager.selectDisplay(display.id)
                        } label: {
                            if display.id == selected {
                                Label("\(display.title) (\(display.resolutionText))", systemImage: "checkmark")
                            } else {
                                Text("\(display.title) (\(display.resolutionText))")
                            }
                        }
                    }
                } label: {
                    Label(manager.layout.display(id: selected)?.title ?? "Screen", systemImage: "display")
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct ModifierBar: View {
    @ObservedObject var manager: SessionManager

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<KeyModifiers.toolbarOrder.count, id: \.self) { index in
                    let item = KeyModifiers.toolbarOrder[index]
                    let active = manager.keyboard.stickyModifiers.contains(item.modifier)
                    Button(item.label) { manager.toggleModifier(item.modifier) }
                        .buttonStyle(.bordered)
                        .tint(active ? Color.accentColor : Color.gray)
                }
                ForEach([SpecialKey.escape, .tab, .arrowLeft, .arrowUp, .arrowDown, .arrowRight, .home, .end]) { key in
                    Button(key.label) { Task { await manager.press(key) } }
                        .buttonStyle(.bordered)
                }
            }
            .padding(8)
        }
        .background(.regularMaterial)
    }
}
