import ChargerKit
import SwiftUI

/// The charger's built-in screen.
struct DisplaySettingsView: View {
    @Environment(ChargerStore.self) private var store
    @State private var failure: CommandFailure?
    @State private var brightness: Double = 80
    @State private var editingBrightness = false

    var body: some View {
        NavigationStack {
            Form {
                if !store.phase.isReady {
                    NotConnectedSection()
                }

                Section("Brightness") {
                    HStack(spacing: 12) {
                        Image(systemName: "sun.min")
                            .foregroundStyle(.secondary)
                        Slider(value: $brightness, in: 25...100, step: 5) { editing in
                            editingBrightness = editing
                            if !editing {
                                store.run(.setting(.brightness(UInt8(brightness))), failure: $failure)
                            }
                        }
                        Image(systemName: "sun.max.fill")
                            .foregroundStyle(.secondary)
                        Text(verbatim: "\(Int(brightness))%")
                            .monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                            .contentTransition(.numericText())
                    }
                }

                Section {
                    Picker("Auto-Lock", selection: Binding(
                        get: { store.settings?.screenTimeout.flatMap(ScreenTimeout.init(rawValue:)) },
                        set: { if let value = $0 { store.run(.setting(.screenTimeout(value)), failure: $failure) } }
                    )) {
                        if store.settings?.screenTimeout == nil {
                            Text("Unknown").tag(ScreenTimeout?.none)
                        }
                        ForEach(ScreenTimeout.allCases, id: \.self) { timeout in
                            Text(timeout.title).tag(Optional(timeout))
                        }
                    }

                    Picker("Language", selection: Binding(
                        get: { store.lastLanguage },
                        set: { if let value = $0 { store.run(.setting(.language(value)), failure: $failure) } }
                    )) {
                        if store.lastLanguage == nil {
                            Text("Not Set").tag(DeviceLanguage?.none)
                        }
                        ForEach(DeviceLanguage.allCases, id: \.self) { language in
                            Text(language.title).tag(Optional(language))
                        }
                    }
                } header: {
                    Text("Screen")
                } footer: {
                    Text("The charger does not report its display language, so Canker shows the last one sent from this device.")
                }

                Section {
                    Toggle("Auto-Rotate", isOn: Binding(
                        get: { store.settings?.gyroscopeEnabled ?? false },
                        set: { store.run(.setting(.gyroscope($0)), failure: $failure) }
                    ))

                    Picker("Orientation", selection: Binding(
                        get: { store.settings?.screenOrientation.flatMap(ScreenOrientation.init(rawValue:)) ?? .up },
                        set: { store.run(.setting(.orientation($0)), failure: $failure) }
                    )) {
                        ForEach(ScreenOrientation.allCases, id: \.self) { orientation in
                            Label(orientation.title, systemImage: orientation.symbol)
                                .labelStyle(.iconOnly)
                                .tag(orientation)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(store.settings?.gyroscopeEnabled ?? false)
                } header: {
                    Text("Orientation")
                } footer: {
                    Text("Turn off Auto-Rotate to choose which way the screen faces.")
                }
            }
            .scrollContentBackground(.hidden)
            .background { AmbientBackground(power: store.totalPower) }
            .navigationTitle("Display")
            .disabled(!store.phase.isReady)
            .onAppear(perform: syncBrightness)
            .onChange(of: store.settings?.screenBrightness) { syncBrightness() }
            .commandAlert($failure)
        }
    }

    private func syncBrightness() {
        guard !editingBrightness, let value = store.settings?.screenBrightness else { return }
        brightness = Double(max(25, value))
    }
}
