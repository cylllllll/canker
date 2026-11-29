import ChargerKit
import SwiftUI

struct ChargingModeView: View {
    @Environment(ChargerStore.self) private var store
    @State private var failure: CommandFailure?
    @State private var draft = CustomChargingPower(autoExit: false, watts: [100, 45, 15])
    @State private var pendingMode: ChargingMode?

    var body: some View {
        NavigationStack {
            Form {
                if !store.phase.isReady {
                    NotConnectedSection()
                }

                Section {
                    ForEach(ChargingMode.selectable, id: \.code) { mode in
                        modeRow(mode)
                    }
                } header: {
                    Text("Power Allocation")
                } footer: {
                    if let mode = store.chargingMode {
                        Text(mode.summary)
                    }
                }

                if store.chargingMode == .standard {
                    Section {
                        Picker("Allocation", selection: Binding(
                            get: { store.lastFixedAllocation },
                            set: { value in
                                if let value { store.run(.setting(.fixedAllocation(value)), failure: $failure) }
                            }
                        )) {
                            ForEach(FixedAllocation.allCases, id: \.self) { allocation in
                                VStack(alignment: .leading) {
                                    Text(allocation.title)
                                    Text(allocation.summary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .tag(Optional(allocation))
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: {
                        Text("Standard Allocation")
                    } footer: {
                        Text("The charger does not report this setting back, so Canker shows the last choice sent from this device.")
                    }
                }

                customSection
            }
            .navigationTitle("Charging")
            .disabled(!store.phase.isReady || store.isSendingSetting)
            .onAppear { draft = store.customPower }
            .commandAlert($failure)
            .confirmationDialog(
                "Switch Charging Mode?",
                isPresented: Binding(get: { pendingMode != nil }, set: { if !$0 { pendingMode = nil } }),
                presenting: pendingMode
            ) { mode in
                Button("Switch to \(Text(mode.title))") { apply(mode) }
            } message: { _ in
                Text("Charging may pause for a moment while the charger renegotiates power with your devices.")
            }
        }
    }

    private func modeRow(_ mode: ChargingMode) -> some View {
        Button {
            guard store.chargingMode != mode else { return }
            if store.telemetry?.activePortCount ?? 0 > 0 {
                pendingMode = mode
            } else {
                apply(mode)
            }
        } label: {
            let selected = store.chargingMode == mode
            HStack(spacing: 14) {
                Image(systemName: mode.symbol)
                    .font(.title3)
                    .foregroundStyle(selected ? Color.chargeText : .secondary)
                    .frame(width: 32)
                Text(mode.title)
                    .foregroundStyle(Color.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.chargeText)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: store.chargingMode == mode)
    }

    private func apply(_ mode: ChargingMode) {
        if mode == .custom {
            store.run(.customMode(draft), failure: $failure)
        } else {
            store.run(.chargingMode(mode), failure: $failure)
        }
    }

    private var customSection: some View {
        let total = draft.watts.reduce(0) { $0 + Int($1) }
        let over = total > CustomChargingPower.totalLimit
        return Section {
            ForEach(A2687Port.allCases, id: \.self) { port in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(verbatim: port.label)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Spacer()
                        let watts = draft.watts[port.rawValue]
                        Text(watts == 0 ? String(localized: "Off") : "\(watts) W")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    Slider(value: binding(for: port), in: 0...140, step: 5) {
                        Text(verbatim: port.label)
                    }
                    .tint(Color.charge)
                }
            }
            Toggle("Return to AI Mode", isOn: $draft.autoExit)
            HStack {
                Text("Total")
                Spacer()
                Text(verbatim: "\(total) / \(CustomChargingPower.totalLimit) W")
                    .monospacedDigit()
                    .foregroundStyle(over ? .red : .secondary)
            }
            Button {
                store.run(.customMode(draft), failure: $failure)
            } label: {
                Text(store.chargingMode == .custom ? "Update Limits" : "Use Custom Limits")
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(.black)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.charge)
            .controlSize(.large)
            .disabled(!draft.isValid)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } header: {
            Text("Custom Limits")
        } footer: {
            Text("Each port can be off, or 15 to 140 W, up to 160 W in total. With Return to AI Mode on, plugging a device into a port set to Off switches the charger back to AI mode.")
        }
    }

    /// Slider binding that snaps to the values the firmware accepts: 0, or 15…140.
    private func binding(for port: A2687Port) -> Binding<Double> {
        Binding(
            get: { Double(draft.watts[port.rawValue]) },
            set: { value in
                let snapped: UInt8 = value < 7.5 ? 0 : UInt8(max(15, min(140, value.rounded())))
                draft.watts[port.rawValue] = snapped
            }
        )
    }
}

/// Explains why controls are greyed out.
struct NotConnectedSection: View {
    @Environment(ChargerStore.self) private var store

    var body: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.phase.title)
                        .font(.headline)
                    Text("Connect to your charger to change these settings.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: store.phase.symbol)
                    .foregroundStyle(store.phase.tint)
            }
        }
    }
}
