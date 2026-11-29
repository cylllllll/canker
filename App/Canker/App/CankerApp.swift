import ChargerKit
import SwiftUI

@main
struct CankerApp: App {
    @State private var store = ChargerStore()
    @State private var covers = CoverLibrary()
    @State private var deviceNames = DeviceNameBook()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(covers)
                .environment(deviceNames)
                .task {
                    // `-demo` starts on the simulated charger: handy for screenshots and UI work.
                    if ProcessInfo.processInfo.arguments.contains("-demo") {
                        store.hasCompletedSetup = true
                        store.enterDemo()
                    } else {
                        store.start()
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { store.flush() }
        }
    }
}
