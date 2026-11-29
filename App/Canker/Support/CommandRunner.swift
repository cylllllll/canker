import ChargerKit
import SwiftUI

/// A failed command, shown in an alert.
struct CommandFailure: Identifiable {
    let id = UUID()
    let error: Error
}

extension View {
    func commandAlert(_ failure: Binding<CommandFailure?>) -> some View {
        alert(
            "Couldn’t Apply",
            isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } }),
            presenting: failure.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            ErrorText(error: failure.error)
        }
    }
}

extension ChargerStore {
    /// Sends a command and reports any failure through `failure`.
    func run(_ command: ChargerCommand, failure: Binding<CommandFailure?>) {
        Task {
            do {
                try await send(command)
            } catch {
                failure.wrappedValue = CommandFailure(error: error)
            }
        }
    }
}
