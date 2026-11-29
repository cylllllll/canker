import Charts
import ChargerKit
import SwiftUI

struct OverviewView: View {
    @Environment(ChargerStore.self) private var store
    @State private var showingPicker = false
    @State private var failure: CommandFailure?

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.telemetry == nil {
                    ConnectPrompt(showingPicker: $showingPicker)
                        .containerRelativeFrame(.vertical) { height, _ in height * 0.8 }
                } else {
                    VStack(spacing: 16) {
                        if let warning = store.warning {
                            WarningBanner(warning: warning)
                        }
                        PowerHero()
                        GlassEffectContainer(spacing: 16) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                                ForEach(A2687Port.allCases, id: \.self) { port in
                                    PortCard(port: port, failure: $failure)
                                }
                            }
                        }
                        LivePowerChart()
                    }
                    .padding()
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                }
            }
            .background { AmbientBackground(power: store.totalPower) }
            .navigationTitle(store.isDemo ? String(localized: "Demo Charger") : (store.savedChargerName ?? "Anker Prime 160W"))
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

/// Shown until the first reading arrives.
private struct ConnectPrompt: View {
    @Environment(ChargerStore.self) private var store
    @Binding var showingPicker: Bool

    var body: some View {
        ContentUnavailableView {
            Label(store.phase.title, systemImage: store.phase.symbol)
                .symbolEffect(.variableColor.iterative, isActive: store.phase.isBusy || store.phase == .scanning)
        } description: {
            VStack(spacing: 12) {
                switch store.phase {
                case .failed(let failure):
                    Text(failure.message)
                case .negotiating(let stage):
                    ProgressView(value: stage.progress)
                        .frame(maxWidth: 220)
                    Text("Exchanging keys with the charger…")
                case .connecting:
                    Text("Keep the charger nearby. It accepts one connection at a time, so fully close the Anker app first.")
                case .bluetoothUnavailable(.unauthorized):
                    Text("Allow Bluetooth for Canker in Settings to talk to your charger.")
                default:
                    if store.savedChargerID == nil {
                        Text("Monitor and control your Anker Prime 160W charger over Bluetooth.")
                    } else {
                        Text("Waiting for your charger to come into range…")
                    }
                }
            }
        } actions: {
            if !store.isDemo && (store.savedChargerID == nil || !store.phase.isBusy) {
                Button {
                    showingPicker = true
                } label: {
                    Label("Find Charger", systemImage: "magnifyingglass")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            }
            if case .bluetoothUnavailable(.unauthorized) = store.phase {
                Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                    .buttonStyle(.glass)
            }
            if !store.isDemo {
                Button("Try the Demo Charger") { store.enterDemo() }
                    .buttonStyle(.glass)
            }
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
                .foregroundStyle(.yellow)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .glassEffect(.regular.tint(.yellow.opacity(0.18)), in: .rect(cornerRadius: 20))
    }
}

/// Total output against the 160 W budget.
private struct PowerHero: View {
    @Environment(ChargerStore.self) private var store

    var body: some View {
        let total = store.totalPower
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Total Output")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Format.watts(total))
                        .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: total))
                    Text(verbatim: "W")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    if let mode = store.chargingMode {
                        Label(mode.title, systemImage: mode.symbol)
                    }
                    if let count = store.telemetry?.activePortCount {
                        Text("\(count) of 3 charging")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Gauge(value: min(total, 160), in: 0...160) {
                Text(verbatim: "160 W")
            } currentValueLabel: {
                Text("\(Int((min(total, 160) / 160 * 100).rounded()))%")
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(total > 140 ? .orange : .green)
            .scaleEffect(1.4)
            .padding(.trailing, 12)
        }
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .animation(.smooth, value: total)
        .accessibilityElement(children: .combine)
    }
}

/// One USB-C port: live readings, power switch and auto-off timer.
private struct PortCard: View {
    @Environment(ChargerStore.self) private var store
    let port: A2687Port
    @Binding var failure: CommandFailure?

    private static let timerChoices: [UInt32] = [15 * 60, 30 * 60, 3600, 2 * 3600, 4 * 3600, 8 * 3600]

    var body: some View {
        let reading = store.port(port)
        let isOn = reading?.isOn ?? false
        let delivering = reading?.isDelivering ?? false

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(verbatim: port.label)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(port.tint.gradient, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle(reading))
                        .font(.subheadline.weight(.semibold))
                    if let profile = reading?.chargingProfile {
                        Text(verbatim: profile.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let cable = reading?.cable?.title {
                        Text(cable)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if store.busyPorts.contains(port.rawValue) {
                    ProgressView()
                } else {
                    Toggle("Power", isOn: Binding(
                        get: { isOn },
                        set: { store.run(.portOutput(port, on: $0), failure: $failure) }
                    ))
                    .labelsHidden()
                    .tint(port.tint)
                    .disabled(!store.phase.isReady)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                let watts = isOn ? (reading?.power ?? 0) : 0
                Text(Format.watts(watts))
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: watts))
                    .foregroundStyle(delivering ? .primary : .secondary)
                Text(verbatim: "W")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 16) {
                Metric(value: reading?.voltage ?? 0, unit: "V", digits: 2)
                Metric(value: reading?.current ?? 0, unit: "A", digits: 2)
                Spacer()
                timerMenu(reading)
            }
        }
        .padding(18)
        .glassEffect(
            .regular.tint(delivering ? port.tint.opacity(0.22) : nil).interactive(),
            in: .rect(cornerRadius: 28)
        )
        .animation(.smooth, value: reading?.power)
        .sensoryFeedback(.selection, trigger: isOn)
    }

    private func statusTitle(_ reading: PortTelemetry?) -> LocalizedStringKey {
        guard let reading else { return "No Data" }
        if !reading.isOn { return "Off" }
        if reading.isDelivering { return "Charging" }
        return reading.isCableAttached == true ? "Cable Connected" : "Idle"
    }

    @ViewBuilder
    private func timerMenu(_ reading: PortTelemetry?) -> some View {
        let running = reading?.control?.runningCountdown
        Menu {
            Section("Turn Off After") {
                ForEach(Self.timerChoices, id: \.self) { seconds in
                    Button(Duration.seconds(Int(seconds)).formatted(.units(allowed: [.hours, .minutes], width: .wide))) {
                        store.run(.portTimer(port, seconds: seconds), failure: $failure)
                    }
                }
            }
            if running != nil {
                Button("Cancel Timer", systemImage: "xmark", role: .destructive) {
                    store.run(.portTimer(port, seconds: 0), failure: $failure)
                }
            }
        } label: {
            if let running, let received = store.telemetry?.receivedAt {
                Label {
                    Text(received.addingTimeInterval(TimeInterval(running.remaining)), style: .timer)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "timer")
                }
                .font(.footnote.weight(.semibold))
            } else {
                Image(systemName: "timer")
                    .accessibilityLabel("Auto-Off Timer")
            }
        }
        .buttonStyle(.glass)
        .disabled(!store.phase.isReady || !(reading?.isOn ?? false))
    }
}

private struct Metric: View {
    let value: Double
    let unit: String
    let digits: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value.formatted(.number.precision(.fractionLength(digits))))
                .font(.callout.weight(.medium).monospacedDigit())
                .contentTransition(.numericText(value: value))
            Text(verbatim: unit)
                .font(.caption)
                .foregroundStyle(.secondary)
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
            .chartForegroundStyleScale([
                "C1": A2687Port.c1.tint.gradient,
                "C2": A2687Port.c2.tint.gradient,
                "C3": A2687Port.c3.tint.gradient,
            ])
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
            .frame(height: 200)
        }
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

/// Soft colour behind the glass, so it has something to refract. Warms with load.
struct AmbientBackground: View {
    var power: Double

    var body: some View {
        let load = min(max(power / 160, 0), 1)
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [Float(0.5 + load * 0.1), 0.45], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: [
                .orange.opacity(0.18 + load * 0.2), .clear, .cyan.opacity(0.16),
                .clear, .green.opacity(0.08 + load * 0.12), .clear,
                .purple.opacity(0.14), .clear, .blue.opacity(0.14),
            ]
        )
        .background(Color(.systemGroupedBackground))
        .ignoresSafeArea()
        .animation(.smooth(duration: 1.2), value: load)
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
                Button("Find Charger", systemImage: "magnifyingglass") { showingPicker = true }
                if store.savedChargerID != nil {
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
