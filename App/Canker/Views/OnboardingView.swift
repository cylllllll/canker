import ChargerKit
import SwiftUI

/// First-run setup, as in Charker: welcome, sign in to the Anker account the
/// charger is bound to, then find the charger.
struct OnboardingView: View {
    @Environment(ChargerStore.self) private var store
    @State private var step: Step = .welcome
    @State private var signingIn = false
    @State private var enteringID = false

    enum Step: Int { case welcome, account, connect }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            VStack(spacing: 0) {
                switch step {
                case .welcome:
                    page(
                        title: "Canker",
                        detail: "See and control your Anker Prime 160W over Bluetooth: live power for every port, charging modes, the charger’s screen and your energy use."
                    ) {
                        ChargerModelView(telemetry: nil)
                            .frame(height: 300)
                    } actions: {
                        primary("Get Started") { advance(to: .account) }
                        Button("Try the Demo Charger") { finish(demo: true) }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                    }
                case .account:
                    page(
                        title: "Anker Account",
                        detail: "The 160W only keeps streaming to the Anker account it is bound to. Without it, the charger may disconnect every minute and refuse controls. Canker signs in once to look up the account ID; your password is never stored."
                    ) {
                        Image(systemName: store.hasValidAccount ? "checkmark.seal.fill" : "person.badge.key.fill")
                            .font(.system(size: 72))
                            .foregroundStyle(store.hasValidAccount ? Color.chargeText : .secondary)
                            .frame(height: 200)
                            .contentTransition(.symbolEffect(.replace))
                    } actions: {
                        if store.hasValidAccount {
                            primary("Continue") { advance(to: .connect) }
                        } else {
                            primary("Sign In with Anker Account") { signingIn = true }
                            Button("Enter Account ID Manually") { enteringID = true }
                                .buttonStyle(.glass)
                                .controlSize(.large)
                            Button("Skip for Now") { advance(to: .connect) }
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                case .connect:
                    VStack(spacing: 0) {
                        DevicePickerList(onConnect: { finish(demo: false) })
                        Toggle("Allow Port Control", isOn: $store.allowPortControl)
                            .padding()
                            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
                            .padding()
                    }
                    .navigationTitle("Find Your Charger")
                }
            }
            .background(Color(.systemGroupedBackground))
            .toolbar {
                if step != .welcome {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back", systemImage: "chevron.left") {
                            advance(to: Step(rawValue: step.rawValue - 1) ?? .welcome)
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Later") { finish(demo: false) }
                }
            }
            .sheet(isPresented: $signingIn) { AccountSignInView() }
            .sheet(isPresented: $enteringID) { NavigationStack { ManualAccountIDView() } }
        }
        .interactiveDismissDisabled()
    }

    private func advance(to next: Step) {
        withAnimation(.smooth) { step = next }
    }

    private func finish(demo: Bool) {
        store.hasCompletedSetup = true
        if demo { store.enterDemo() }
    }

    private func primary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: 320).foregroundStyle(.black)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.charge)
        .controlSize(.large)
    }

    private func page<Hero: View, Actions: View>(
        title: LocalizedStringKey, detail: LocalizedStringKey,
        @ViewBuilder hero: () -> Hero, @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            hero()
            Text(title)
                .font(.largeTitle.weight(.bold))
            Text(detail)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            Spacer(minLength: 0)
            VStack(spacing: 12) { actions() }
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
        .transition(.opacity)
    }
}
