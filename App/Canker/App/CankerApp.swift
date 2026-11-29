import ChargerKit
import SwiftUI

@main
struct CankerApp: App {
    @State private var store = ChargerStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .task {
                    // `-demo` starts on the simulated charger: handy for screenshots and UI work.
                    if ProcessInfo.processInfo.arguments.contains("-demo") {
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
