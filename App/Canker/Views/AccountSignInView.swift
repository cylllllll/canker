import ChargerKit
import SwiftUI

/// Signs in once to learn the account ID the charger is bound to.
struct AccountSignInView: View {
    @Environment(ChargerStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var region = Locale.current.region?.identifier ?? "US"
    @State private var email = ""
    @State private var password = ""
    @State private var phone = ""
    @State private var code = ""
    @State private var working = false
    @State private var codeSentAt: Date?
    @State private var error: AnkerLoginError?

    private let client = AnkerAccountClient()
    private var isChina: Bool { region == "CN" }

    private static let regions: [(code: String, name: String)] = Locale.Region.isoRegions
        .filter { $0.identifier.count == 2 && $0.identifier.allSatisfy(\.isLetter) }
        .compactMap { region in
            Locale.current.localizedString(forRegionCode: region.identifier).map { (region.identifier, $0) }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Region", selection: $region) {
                        ForEach(Self.regions, id: \.code) { region in
                            Text(verbatim: region.name).tag(region.code)
                        }
                    }
                } footer: {
                    Text("Choose the region your Anker account was created in.")
                }

                if isChina {
                    Section {
                        TextField("Phone Number", text: $phone)
                            .keyboardType(.phonePad)
                            .textContentType(.telephoneNumber)
                        HStack {
                            TextField("Verification Code", text: $code)
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let wait = codeSentAt.map { max(0, 60 - Int(context.date.timeIntervalSince($0))) } ?? 0
                                Button(wait > 0 ? "Resend in \(wait)s" : "Send Code") { sendCode() }
                                    .buttonStyle(.glass)
                                    .disabled(wait > 0 || working || !AnkerAccountClient.isValidPhoneNumber(phone))
                                    .monospacedDigit()
                            }
                        }
                    } footer: {
                        Text("Mainland China accounts sign in with a phone number and a text-message code.")
                    }
                } else {
                    Section {
                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .onSubmit(signIn)
                    }
                }

                if let error {
                    Section {
                        Label { Text(error.message) } icon: {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                        }
                    }
                }

                Section {
                } footer: {
                    Text("Your credentials go only to Anker’s servers, encrypted, to look up your account ID. Canker stores the ID and nothing else.")
                }
            }
            .navigationTitle("Anker Account")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else {
                        Button("Sign In", systemImage: "checkmark", action: signIn)
                            .buttonStyle(.glassProminent)
                            .tint(Color.charge)
                            .disabled(isChina ? code.count != 6 : (email.isEmpty || password.isEmpty))
                    }
                }
            }
        }
    }

    private func sendCode() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await client.sendVerificationCode(phoneNumber: phone)
                codeSentAt = Date()
            } catch let failure as AnkerLoginError {
                error = failure
            } catch {}
        }
    }

    private func signIn() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                let account = isChina
                    ? try await client.login(phoneNumber: phone, verificationCode: code)
                    : try await client.login(email: email, password: password, country: region)
                password = ""
                store.accountNickname = account.nickname
                store.ownerUserID = account.userID
                dismiss()
            } catch let failure as AnkerLoginError {
                error = failure
            } catch {}
        }
    }
}
