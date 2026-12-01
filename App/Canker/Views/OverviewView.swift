import Charts
import ChargerKit
import SwiftUI

/// The home screen, in three layers:
/// 1. a plain background,
/// 2. content — the 3D charger, the readings and the chart — on solid surfaces,
/// 3. Liquid Glass controls floating above the content (port switches, toolbar, tab bar).
struct OverviewView: View {
    @Environment(ChargerStore.self) private var store
    @State private var showingPicker = false
    @State private var failure: CommandFailure?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ChargerStage(failure: $failure)

                    if store.telemetry == nil {
                        ConnectPrompt(showingPicker: $showingPicker)
                    } else {
                        if let source = store.remoteSource {
                            RemoteSourceBanner(source: source)
                        }
                        if let warning = store.warning {
                            WarningBanner(warning: warning)
                        }
                        TotalReadout()
                        PortList(failure: $failure)
                        LivePowerChart()
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(store.isDemo ? String(localized: "Demo Charger") : (store.remoteSource?.chargerName ?? store.selectedCharger?.displayName ?? "Anker Prime 160W"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ConnectionStatusMenu(showingPicker: $showingPicker)
                }
            }
            .sheet(isPresented: $showingPicker) {
                NavigationStack { DevicePickerView() }
            }
            .commandAlert($failure)
        }
    }
}

// MARK: - Stage

/// The 3D charger with the glass port switches floating over its base.
private struct ChargerStage: View {
    @Environment(ChargerStore.self) private var store
    @Environment(CoverLibrary.self) private var library
    @Binding var failure: CommandFailure?

    var body: some View {
        ZStack(alignment: .bottom) {
            ChargerModelView(telemetry: store.telemetry, screen: modelScreen)
                .frame(height: 330)
                .opacity(store.telemetry == nil ? 0.55 : 1)
                .animation(.smooth, value: store.telemetry == nil)

            if store.telemetry != nil {
                PortSwitchBar(failure: $failure)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.top, 8)
    }

    private var modelScreen: ModelScreenContent {
        guard let id = library.modelArtworkID,
              let artwork = library.artworks.first(where: { $0.id == id }),
              let image = library.rendered(artwork) else { return .live }
        return .picture(image)
    }
}

/// Floating Liquid Glass switches, one per port, in the blue of the charger's ports when on.
private struct PortSwitchBar: View {
    @Environment(ChargerStore.self) private var store
    @Binding var failure: CommandFailure?
    @State private var confirmingOff: A2687Port?
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                ForEach(A2687Port.allCases, id: \.self) { port in
                    switchButton(port)
                }
            }
        }
        .confirmationDialog(
            "Turn off this port?",
            isPresented: Binding(get: { confirmingOff != nil }, set: { if !$0 { confirmingOff = nil } }),
            presenting: confirmingOff
        ) { port in
            Button("Turn Off \(port.label)", role: .destructive) {
                store.run(.portOutput(port, on: false), failure: $failure)
            }
        } message: { _ in
            Text("The device plugged into this port will stop charging.")
        }
    }

    private func switchButton(_ port: A2687Port) -> some View {
        let reading = store.port(port)
        let isOn = reading?.isOn ?? false
        let busy = store.busyPorts.contains(port.rawValue)
        return Button {
            if isOn, reading?.isDelivering == true {
                confirmingOff = port
            } else {
                store.run(.portOutput(port, on: !isOn), failure: $failure)
            }
        } label: {
            HStack(spacing: 7) {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    USBCPortIcon()
                        .frame(width: 22)
                }
                Text(verbatim: port.label)
                    .fontWeight(.semibold)
            }
            .font(.subheadline)
            .foregroundStyle(isOn ? Color.white : Color.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(.port).interactive() : .regular.interactive(), in: .capsule)
        .glassEffectID(port, in: glass)
        .disabled(!store.phase.isReady || busy)
        .sensoryFeedback(.impact(weight: .medium), trigger: isOn)
        .accessibilityLabel(Text(verbatim: port.label))
        .accessibilityValue(isOn ? Text("On") : Text("Off"))
    }
}

// MARK: - Content

/// Total output as plain type, no container.
private struct TotalReadout: View {
    @Environment(ChargerStore.self) private var store

    var body: some View {
        let total = store.totalPower
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Format.watts(total))
                    .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: total))
                Text(verbatim: "W")
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Text("of 160 W")
                if let mode = store.chargingMode {
                    Text(verbatim: "·")
                    Label(mode.title, systemImage: mode.symbol)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            ProgressView(value: min(total, 160), total: 160)
                .tint(Color.charge)
                .frame(maxWidth: 260)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth, value: total)
        .accessibilityElement(children: .combine)
    }
}

/// Readings per port on one solid surface.
private struct PortList: View {
    @Binding var failure: CommandFailure?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(A2687Port.allCases, id: \.self) { port in
                PortRow(port: port, failure: $failure)
                if port != .c3 {
                    Divider().padding(.leading, 72)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }
}

private struct PortRow: View {
    @Environment(ChargerStore.self) private var store
    let port: A2687Port
    @Binding var failure: CommandFailure?
    @State private var customTimer = false
    @State private var namingDevice: USBDeviceID?
    @State private var nameDraft = ""
    @Environment(DeviceNameBook.self) private var deviceNames

    private static let timerChoices: [UInt32] = [15 * 60, 30 * 60, 3600, 2 * 3600, 4 * 3600, 8 * 3600]

    var body: some View {
        let reading = store.port(port)
        let isOn = reading?.isOn ?? false
        let delivering = reading?.isDelivering ?? false
        let watts = isOn ? (reading?.power ?? 0) : 0

        HStack(spacing: 14) {
            VStack(spacing: 3) {
                USBCPortIcon()
                    .frame(width: 22)
                Text(verbatim: port.label)
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(isOn ? Color.port : .secondary)
            .frame(width: 44, height: 44)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 3) {
                statusTitle(reading)
                    .font(.subheadline.weight(.semibold))
                Group {
                    if delivering, let reading {
                        Text(verbatim: "\(reading.voltage.formatted(.number.precision(.fractionLength(2)))) V · \(reading.current.formatted(.number.precision(.fractionLength(2)))) A")
                            .monospacedDigit()
                    } else if let cable = reading?.cable?.title {
                        Text(cable)
                    }
                    if let device = reading?.connectedDevice, !device.isNoIdentity, !device.isUnidentified {
                        Text(verbatim: USBVendors.describe(device, customName: deviceNames.name(for: device)))
                            .contextMenu {
                                Button("Name This Device…", systemImage: "pencil") {
                                    nameDraft = deviceNames.name(for: device) ?? ""
                                    namingDevice = device
                                }
                            }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                timerLabel(reading)
            }

            Spacer(minLength: 8)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Format.watts(watts))
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText(value: watts))
                    .foregroundStyle(delivering ? Color.chargeText : .secondary)
                Text(verbatim: "W")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            timerMenu(reading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .animation(.smooth, value: watts)
        .alert("Name This Device", isPresented: Binding(get: { namingDevice != nil }, set: { if !$0 { namingDevice = nil } })) {
            TextField("Name", text: $nameDraft)
            Button("Save") {
                if let namingDevice { deviceNames.setName(nameDraft, for: namingDevice) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Chargers only see a vendor and product number, not the exact model. Give \(namingDevice?.hexDescription ?? "") a name and Canker will use it on every port.")
        }
    }

    private func statusTitle(_ reading: PortTelemetry?) -> Text {
        guard let reading else { return Text("No Data") }
        if !reading.isOn { return Text("Off") }
        if reading.isDelivering {
            if let profile = reading.chargingProfile { return Text(verbatim: profile.label) }
            return Text("Charging")
        }
        return reading.isCableAttached == true ? Text("Cable Connected") : Text("Idle")
    }

    @ViewBuilder
    private func timerLabel(_ reading: PortTelemetry?) -> some View {
        if let running = reading?.control?.runningCountdown, let received = store.telemetry?.receivedAt {
            Label {
                Text(received.addingTimeInterval(TimeInterval(running.remaining)), style: .timer)
                    .monospacedDigit()
            } icon: {
                Image(systemName: "timer")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.chargeText)
        }
    }

    private func timerMenu(_ reading: PortTelemetry?) -> some View {
        let running = reading?.control?.runningCountdown
        return Menu {
            Section("Turn Off After") {
                ForEach(Self.timerChoices, id: \.self) { seconds in
                    Button(Duration.seconds(Int(seconds)).formatted(.units(allowed: [.hours, .minutes], width: .wide))) {
                        store.run(.portTimer(port, seconds: seconds), failure: $failure)
                    }
                }
                Button("Custom…", systemImage: "slider.horizontal.3") { customTimer = true }
            }
            if running != nil {
                Button("Cancel Timer", systemImage: "xmark", role: .destructive) {
                    store.run(.portTimer(port, seconds: 0), failure: $failure)
                }
            }
        } label: {
            Image(systemName: running == nil ? "timer" : "timer.circle.fill")
                .font(.body)
                .foregroundStyle(running == nil ? Color.secondary : Color.chargeText)
                .frame(width: 32, height: 32)
                .contentShape(.rect)
        }
        .accessibilityLabel("Auto-Off Timer")
        .disabled(!store.phase.isReady || !(reading?.isOn ?? false))
        .sheet(isPresented: $customTimer) {
            CustomTimerSheet(port: port) { seconds in
                store.run(.portTimer(port, seconds: seconds), failure: $failure)
            }
            .presentationDetents([.medium])
        }
    }
}

/// Stacked power per port over the last five minutes.
private struct LivePowerChart: View {
    @Environment(ChargerStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Last 5 Minutes")
                .font(.headline)
            Chart {
                ForEach(store.samples) { sample in
                    ForEach(A2687Port.allCases, id: \.self) { port in
                        AreaMark(
                            x: .value("Time", sample.date),
                            y: .value("Power", sample.ports[port.rawValue]),
                            stacking: .standard
                        )
                        .foregroundStyle(by: .value("Port", port.label))
                        .interpolationMethod(.monotone)
                    }
                }
            }
            .chartForegroundStyleScale(A2687Port.chartScale)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let watts = value.as(Double.self) { Text(verbatim: "\(Int(watts)) W") }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .minute)) {
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .frame(height: 180)
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }
}

/// Says the readings come from another device through iCloud, and how fresh they are.
private struct RemoteSourceBanner: View {
    let source: RemoteLiveSource

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let age = max(0, Int(context.date.timeIntervalSince(source.updatedAt)))
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live from \(source.deviceName) via iCloud")
                        .font(.subheadline.weight(.semibold))
                    Text("Updated \(age) s ago · read-only on this device")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "icloud.fill")
                    .foregroundStyle(Color.port)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        }
    }
}

private struct WarningBanner: View {
    let warning: LinkWarning

    var body: some View {
        Label {
            switch warning {
            case .identityRejected:
                Text("The charger did not accept this Anker account. Readings may continue, but controls will be refused. Sign in with the account the charger is bound to.")
            case .stageSkipped:
                Text("The charger skipped a connection step. Some controls may not work.")
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
    }
}

/// Shown under the model until the first reading arrives.
private struct ConnectPrompt: View {
    @Environment(ChargerStore.self) private var store
    @Binding var showingPicker: Bool

    var body: some View {
        VStack(spacing: 14) {
            Text(store.phase.title)
                .font(.title2.weight(.semibold))
            Group {
                switch store.phase {
                case .failed(let failure):
                    Text(failure.message)
                case .negotiating(let stage):
                    ProgressView(value: stage.progress)
                        .tint(Color.charge)
                        .frame(maxWidth: 220)
                case .connecting:
                    Text("Keep the charger nearby. It accepts one connection at a time, so fully close the Anker app first.")
                case .bluetoothUnavailable(.unauthorized):
                    Text("Allow Bluetooth for Canker in Settings to talk to your charger.")
                default:
                    if store.selectedChargerID == nil {
                        Text("Monitor and control your Anker Prime 160W charger over Bluetooth.")
                    } else {
                        Text("Waiting for your charger to come into range…")
                    }
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

            if !store.isDemo {
                VStack(spacing: 12) {
                    if store.selectedChargerID == nil || !store.phase.isBusy {
                        Button {
                            showingPicker = true
                        } label: {
                            Label("Find Charger", systemImage: "magnifyingglass")
                                .frame(maxWidth: 240)
                                .foregroundStyle(.black)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Color.charge)
                        .controlSize(.large)
                    }
                    if case .bluetoothUnavailable(.unauthorized) = store.phase {
                        Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                            .buttonStyle(.glass)
                    }
                    Button("Try the Demo Charger") { store.enterDemo() }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                }
                .padding(.top, 6)
            }
        }
        .padding(.horizontal)
    }
}

/// Toolbar button that shows the link state and offers connection actions.
struct ConnectionStatusMenu: View {
    @Environment(ChargerStore.self) private var store
    @Binding var showingPicker: Bool

    var body: some View {
        Menu {
            Section {
                Text(store.phase.title)
            }
            if store.isDemo {
                Button("Leave Demo", systemImage: "xmark.circle") { store.exitDemo() }
            } else {
                if store.savedChargers.count > 1 {
                    Section("My Chargers") {
                        ForEach(store.savedChargers) { charger in
                            Button {
                                store.switchTo(charger)
                            } label: {
                                if charger.id == store.selectedChargerID {
                                    Label(charger.displayName, systemImage: "checkmark")
                                } else {
                                    Text(verbatim: charger.displayName)
                                }
                            }
                        }
                    }
                }
                Button("Find Charger", systemImage: "magnifyingglass") { showingPicker = true }
                if store.selectedChargerID != nil {
                    Button("Reconnect", systemImage: "arrow.clockwise") { store.reconnect() }
                    Button("Disconnect", systemImage: "bolt.horizontal.circle", role: .destructive) { store.disconnect() }
                }
            }
        } label: {
            Image(systemName: store.phase.symbol)
                .foregroundStyle(store.phase.tint)
                .symbolEffect(.variableColor.iterative, isActive: store.phase.isBusy)
                .accessibilityLabel(store.phase.title)
        }
    }
}

/// Any countdown from 1 minute to 23 h 55 min — the firmware's range.
private struct CustomTimerSheet: View {
    let port: A2687Port
    let apply: (UInt32) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var hours = 1
    @State private var minutes = 0

    static let maximumMinutes = 1435

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 0) {
                    Picker("Hours", selection: $hours) {
                        ForEach(0..<24) { Text("\($0) h").tag($0) }
                    }
                    Picker("Minutes", selection: $minutes) {
                        ForEach(0..<60) { Text("\($0) min").tag($0) }
                    }
                }
                .pickerStyle(.wheel)
                Text("1 minute to 23 h 55 min.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle(Text("Turn Off \(port.label) After"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start", systemImage: "checkmark") {
                        apply(UInt32(total) * 60)
                        dismiss()
                    }
                    .disabled(total < 1 || total > Self.maximumMinutes)
                }
            }
        }
    }

    private var total: Int { hours * 60 + minutes }
}
