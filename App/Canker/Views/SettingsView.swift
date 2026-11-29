import ChargerKit
import SwiftUI

struct SettingsView: View {
    @Environment(ChargerStore.self) private var store
    @State private var signingIn = false
    @State private var confirmingForget = false
    @State private var revealSerial = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section("Charger") {
                    if let name = store.savedChargerName ?? store.savedChargerID.map({ _ in "Anker Prime 160W" }) {
                        LabeledContent("Saved Charger", value: name)
                        LabeledContent("Status") {
                            Label(store.phase.title, systemImage: store.phase.symbol)
                                .foregroundStyle(store.phase.tint)
                        }
                        Button("Reconnect", systemImage: "arrow.clockwise") { store.reconnect() }
                            .disabled(store.isDemo)
                        Button("Forget This Charger", systemImage: "trash", role: .destructive) {
                            confirmingForget = true
                        }
                        .confirmationDialog("Forget this charger?", isPresented: $confirmingForget, titleVisibility: .visible) {
                            Button("Forget", role: .destructive) { store.forgetCharger() }
                        } message: {
                            Text("Canker will stop reconnecting to it. Your energy history is kept.")
                        }
                    }
                    NavigationLink {
                        DevicePickerView()
                    } label: {
                        Label("Find Chargers", systemImage: "magnifyingglass")
                    }
                }

                Section {
                    accountStatus
                    Button("Sign In with Anker Account", systemImage: "person.badge.key") { signingIn = true }
                    NavigationLink {
                        ManualAccountIDView()
                    } label: {
                        Label("Enter Account ID Manually", systemImage: "number")
                    }
                } header: {
                    Text("Anker Account")
                } footer: {
                    Text("The 160W only keeps streaming to the Anker account it is bound to. Canker signs in once to look up that account ID; your password is never stored.")
                }

                Section {
                    Toggle("Allow Port Control", isOn: $store.allowPortControl)
                } header: {
                    Text("Controls")
                } footer: {
                    Text("Turning a port off or setting an auto-off timer cuts power to whatever is plugged into it.")
                }

                Section {
                    Toggle("Demo Charger", isOn: Binding(
                        get: { store.isDemo },
                        set: { $0 ? store.enterDemo() : store.exitDemo() }
                    ))
                } footer: {
                    Text("Explore Canker with a simulated charger. Demo readings are never added to your energy history.")
                }

                if let info = store.deviceInfo {
                    Section("Device") {
                        LabeledContent("Model", value: info.productName ?? "A2687")
                        if let firmware = info.firmwareVersion {
                            LabeledContent("Firmware", value: firmware)
                        }
                        if let serial = info.serialNumber {
                            LabeledContent("Serial Number") {
                                Text(verbatim: serial)
                                    .monospaced()
                                    .blur(radius: revealSerial ? 0 : 5)
                                    .onTapGesture { withAnimation { revealSerial.toggle() } }
                            }
                        }
                        if let mac = info.macAddress {
                            LabeledContent("Bluetooth Address") {
                                Text(verbatim: mac)
                                    .monospaced()
                                    .blur(radius: revealSerial ? 0 : 5)
                                    .onTapGesture { withAnimation { revealSerial.toggle() } }
                            }
                        }
                    }
                }

                Section("Diagnostics") {
                    NavigationLink {
                        ConnectionLogView()
                    } label: {
                        Label("Connection Log", systemImage: "list.bullet.rectangle")
                    }
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.versionString)
                    Link(destination: URL(string: "https://github.com/qzz0518/Charker")!) {
                        Label("Based on Charker (MIT)", systemImage: "heart")
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text("Canker is an independent open-source project. It is not affiliated with or endorsed by Anker. Anker and Anker Prime are trademarks of their owner.")
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $signingIn) {
                AccountSignInView()
            }
        }
    }

    @ViewBuilder
    private var accountStatus: some View {
        if store.hasValidAccount {
            LabeledContent {
                if store.warning == .identityRejected {
                    Text("Rejected").foregroundStyle(.orange)
                } else {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.accountNickname ?? String(localized: "Account ID Set"))
                    Text(verbatim: String(store.ownerUserID.prefix(6)) + "…" + String(store.ownerUserID.suffix(4)))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            Button("Remove Account ID", role: .destructive) {
                store.ownerUserID = ""
                store.accountNickname = nil
            }
        } else {
            Label("No account ID — the charger may disconnect every minute and refuse controls.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .font(.subheadline)
        }
    }
}

extension Bundle {
    var versionString: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return "\(version) (\(build))"
    }
}

/// Lists nearby chargers and connects to the chosen one.
struct DevicePickerView: View {
    @Environment(ChargerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showOthers = false

    var body: some View {
        let likely = store.discovered.filter(\.isLikelyCharger)
        let others = store.discovered.filter { !$0.isLikelyCharger && $0.name != nil }
        List {
            Section {
                if likely.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for chargers…")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(likely) { charger in
                    row(charger)
                }
            } header: {
                Text("Nearby Chargers")
            } footer: {
                Text("Fully close the Anker app on your phone first: the charger accepts one Bluetooth connection at a time and may not appear while another device is connected.")
            }

            if !others.isEmpty {
                Section("Other Devices", isExpanded: $showOthers) {
                    ForEach(others) { charger in
                        row(charger)
                    }
                }
            }

            Section {
                Button("Use the Demo Charger", systemImage: "play.circle") {
                    store.enterDemo()
                    dismiss()
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Find Charger")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done", systemImage: "xmark") { dismiss() }
            }
        }
        .onAppear {
            if store.isDemo { store.exitDemo() }
            store.startScanning()
        }
        .onDisappear { store.stopScanning() }
    }

    private func row(_ charger: DiscoveredCharger) -> some View {
        Button {
            store.connect(to: charger)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: charger.isLikelyCharger ? "bolt.batteryblock.fill" : "dot.radiowaves.left.and.right")
                    .font(.title2)
                    .foregroundStyle(charger.isLikelyCharger ? .green : .secondary)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(charger.name ?? String(localized: "Unnamed Device"))
                        .foregroundStyle(.primary)
                    if charger.id == store.savedChargerID {
                        Text("Saved")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                SignalBars(rssi: charger.rssi)
            }
        }
    }
}

private struct SignalBars: View {
    let rssi: Int

    var body: some View {
        let level = rssi >= -60 ? 1.0 : rssi >= -75 ? 0.66 : rssi >= -90 ? 0.33 : 0.05
        Image(systemName: "cellularbars", variableValue: level)
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text(verbatim: "\(rssi) dBm"))
    }
}

/// Paste an account ID copied from elsewhere.
struct ManualAccountIDView: View {
    @Environment(ChargerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        let valid = AnkerAccount.isValidUserID(draft)
        Form {
            Section {
                TextField("40 hexadecimal characters", text: $draft, axis: .vertical)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                if !draft.isEmpty && !valid {
                    Text("An account ID is 40 characters of 0–9 and a–f.")
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Account ID")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    store.ownerUserID = draft
                    store.accountNickname = nil
                    dismiss()
                }
                .disabled(!valid)
            }
        }
        .onAppear { draft = store.ownerUserID }
    }
}

struct ConnectionLogView: View {
    @Environment(ChargerStore.self) private var store

    var body: some View {
        List(store.log.reversed()) { entry in
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.date, format: .dateTime.hour().minute().second())
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(verbatim: entry.text)
                    .font(.caption.monospaced())
            }
        }
        .overlay {
            if store.log.isEmpty {
                ContentUnavailableView("No Events Yet", systemImage: "list.bullet.rectangle")
            }
        }
        .navigationTitle("Connection Log")
        .toolbar {
            ShareLink(item: store.log.map { "\($0.date.ISO8601Format()) \($0.text)" }.joined(separator: "\n"))
        }
    }
}
