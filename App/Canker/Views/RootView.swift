import ChargerKit
import SwiftUI

enum AppTab: String, Hashable {
    case overview, charging, display, energy, settings

    /// `-tab energy` opens a specific tab, for screenshots.
    static var initial: AppTab {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-tab"), index + 1 < arguments.count else { return .overview }
        return AppTab(rawValue: arguments[index + 1]) ?? .overview
    }
}

struct RootView: View {
    @Environment(ChargerStore.self) private var store
    @State private var tab: AppTab = AppTab.initial

    var body: some View {
        TabView(selection: $tab) {
            Tab("Overview", systemImage: "bolt.fill", value: .overview) {
                OverviewView()
            }
            Tab("Charging", systemImage: "gauge.with.dots.needle.67percent", value: .charging) {
                ChargingModeView()
            }
            Tab("Display", systemImage: "sun.max", value: .display) {
                DisplaySettingsView()
            }
            Tab("Energy", systemImage: "chart.bar.xaxis", value: .energy) {
                EnergyView()
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: store.telemetry != nil && tab != .overview) {
            LivePowerAccessory()
        }
        .fullScreenCover(isPresented: Binding(get: { !store.hasCompletedSetup }, set: { _ in })) {
            OnboardingView()
        }
    }
}

/// The live readout that rides above the tab bar on the other tabs.
struct LivePowerAccessory: View {
    @Environment(ChargerStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bolt.fill")
                .foregroundStyle(Color.chargeText)
                .symbolEffect(.pulse, isActive: store.totalPower > 0.5)
            Text("\(Format.watts(store.totalPower)) W")
                .font(.headline.monospacedDigit())
                .contentTransition(.numericText(value: store.totalPower))
            Spacer(minLength: 0)
            ForEach(A2687Port.allCases, id: \.self) { port in
                let watts = store.port(port).map { $0.isOn ? $0.power : 0 } ?? 0
                Text(verbatim: "\(port.label) \(Format.watts(watts, digits: 0))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(watts > 0.5 ? Color.chargeText : .secondary)
            }
        }
        .padding(.horizontal)
        .animation(.smooth, value: store.totalPower)
        .accessibilityElement(children: .combine)
    }
}
