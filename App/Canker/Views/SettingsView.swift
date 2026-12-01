import ChargerKit
import CoreTransferable
import UniformTypeIdentifiers
import SwiftUI

struct SettingsView: View {
    @Environment(ChargerStore.self) private var store
    @Environment(CloudSync.self) private var cloud
    @State private var signingIn = false
    @State private var renaming: SavedCharger?
    @State private var forgetting: SavedCharger?
    @State private var nicknameDraft = ""
    @State private var revealSerial = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    ForEach(store.savedChargers) { charger in
                        ChargerRow(charger: charger, renaming: $renaming, forgetting: $forgetting)
                    }
                    NavigationLink {
                        DevicePickerView()
                    } label: {
                        Label(store.savedChargers.isEmpty ? "Find Charger" : "Add Charger", systemImage: "plus")
                    }
                } header: {
                    Text("My Chargers")
                } footer: {
                    if store.savedChargers.count > 1 {
                        Text("Tap a charger to switch to it. Swipe to rename or forget.")
                    }
                }

                Section {
                    NavigationLink {
                        ChargingModeView()
                    } label: {
                        LabeledContent {
                            if let mode = store.chargingMode { Text(mode.title) }
                        } label: {
                            Label("Charging Mode", systemImage: "gauge.with.dots.needle.67percent")
                        }
                    }
                    NavigationLink {
                        DisplaySettingsView()
                    } label: {
                        Label("Charger Display", systemImage: "sun.max")
                    }
                    NavigationLink {
                        ScreensaverListView()
                    } label: {
                        Label("Screensavers", systemImage: "photo.on.rectangle")
                    }
                } header: {
                    Text("Charger Settings")
                }

                Section {
                    Toggle(isOn: Binding(get: { cloud.isEnabled }, set: { cloud.isEnabled = $0 })) {
                        Label("iCloud Sync", systemImage: "icloud")
                    }
                    if cloud.isEnabled {
                        LabeledContent("Status") {
                            Text(cloudStatus)
                                .foregroundStyle(cloud.status == .available ? Color.secondary : Color.orange)
                        }
                        if case .failed(let detail) = cloud.status {
                            Text(verbatim: detail)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        if cloud.status != .available, cloud.status != .checking {
                            Button("Try Again", systemImage: "arrow.clockwise") { cloud.retry() }
                        }
                        if cloud.status == .available {
                            if cloud.otherDeviceCount > 0 {
                                LabeledContent("Other Devices", value: "\(cloud.otherDeviceCount)")
                            }
                            if let last = cloud.lastSyncedAt {
                                LabeledContent("Last Synced") {
                                    Text(last, format: .relative(presentation: .named))
                                }
                            }
                        }
                    }
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Shares live readings, energy history, your Anker account ID and the names you give chargers and devices across your devices signed in to the same Apple Account. While one device is connected to the charger, the others show its readings live.")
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

                Section {
                    NavigationLink {
                        ConnectionLogView()
                    } label: {
                        Label("Connection Log", systemImage: "list.bullet.rectangle")
                    }
                    ShareLink(
                        item: DiagnosticsReport(text: store.diagnosticsReport(
                            appVersion: Bundle.main.versionString,
                            system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
                        )),
                        preview: SharePreview("Canker Diagnostics.txt", image: Image(systemName: "stethoscope"))
                    ) {
                        Label("Export Diagnostics", systemImage: "stethoscope")
                    }
                } header: {
                    Text("Diagnostics")
                } footer: {
                    Text("The report includes connection steps, readings and firmware details. Serial number, Bluetooth address and account ID are redacted.")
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
            .alert("Rename Charger", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $nicknameDraft)
                Button("Save") {
                    if let renaming { store.rename(renaming, to: nicknameDraft) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Give this charger a name, such as Desk or Bedroom.")
            }
            .onChange(of: renaming) { _, charger in nicknameDraft = charger?.nickname ?? "" }
            .confirmationDialog(
                "Forget this charger?",
                isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
                titleVisibility: .visible,
                presenting: forgetting
            ) { charger in
                Button("Forget", role: .destructive) { store.forget(charger) }
            } message: { _ in
                Text("Canker will stop reconnecting to it. Your energy history is kept.")
            }
        }
    }

    private var cloudStatus: LocalizedStringKey {
        switch cloud.status {
        case .off: "Off"
        case .checking: "Checking…"
        case .available: "On"
        case .noAccount: "Sign in to iCloud in the Settings app"
        case .restricted: "iCloud is restricted on this device"
        case .temporarilyUnavailable: "Check your Apple Account in the Settings app"
        case .failed: "iCloud is unavailable right now"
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

/// One saved charger: shows which is selected and its live status.
private struct ChargerRow: View {
    @Environment(ChargerStore.self) private var store
    let charger: SavedCharger
    @Binding var renaming: SavedCharger?
    @Binding var forgetting: SavedCharger?

    var body: some View {
        let selected = store.selectedChargerID == charger.id && !store.isDemo
        Button {
            if !selected { store.switchTo(charger) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "bolt.batteryblock.fill")
                    .font(.title3)
                    .foregroundStyle(selected && store.phase.isReady ? Color.chargeText : .secondary)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: charger.displayName)
                        .foregroundStyle(Color.primary)
                    Group {
                        if selected {
                            Text(store.phase.title)
                        } else if let last = charger.lastConnectedAt {
                            Text("Last connected \(last, format: .relative(presentation: .named))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.chargeText)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button("Forget", systemImage: "trash", role: .destructive) { forgetting = charger }
            Button("Rename", systemImage: "pencil") { renaming = charger }
                .tint(.gray)
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") { renaming = charger }
            if selected {
                Button("Reconnect", systemImage: "arrow.clockwise") { store.reconnect() }
            }
            Button("Forget", systemImage: "trash", role: .destructive) { forgetting = charger }
        }
    }
}

/// The diagnostics report as a text file for the share sheet.
struct DiagnosticsReport: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { Data($0.text.utf8) }
            .suggestedFileName("Canker Diagnostics.txt")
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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DevicePickerList(onConnect: { dismiss() })
            .navigationTitle("Find Charger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", systemImage: "xmark") { dismiss() }
                }
            }
    }
}

struct DevicePickerList: View {
    @Environment(ChargerStore.self) private var store
    var onConnect: () -> Void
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
                    store.hasCompletedSetup = true
                    store.enterDemo()
                    onConnect()
                }
            }
        }
        .listStyle(.sidebar)
        .onAppear {
            if store.isDemo { store.exitDemo() }
            store.startScanning()
        }
        .onDisappear { store.stopScanning() }
    }

    private func row(_ charger: DiscoveredCharger) -> some View {
        Button {
            store.connect(to: charger)
            onConnect()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: charger.isLikelyCharger ? "bolt.batteryblock.fill" : "dot.radiowaves.left.and.right")
                    .font(.title2)
                    .foregroundStyle(charger.isLikelyCharger ? Color.chargeText : .secondary)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.savedChargers.first { $0.id == charger.id }?.displayName ?? charger.name ?? String(localized: "Unnamed Device"))
                        .foregroundStyle(Color.primary)
                    if store.savedChargers.contains(where: { $0.id == charger.id }) {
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
