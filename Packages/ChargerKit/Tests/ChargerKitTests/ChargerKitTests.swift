import A2687Protocol
import Foundation
import Testing
@testable import ChargerKit

@Suite struct AnkerAccountTests {
    @Test func validatesUserIDs() {
        #expect(AnkerAccount.isValidUserID(String(repeating: "a1", count: 20)))
        #expect(AnkerAccount.isValidUserID(" " + String(repeating: "AB", count: 20) + "\n"))
        #expect(!AnkerAccount.isValidUserID(String(repeating: "a", count: 39)))
        #expect(!AnkerAccount.isValidUserID(String(repeating: "g", count: 40)))
    }

    @Test func picksRegionalServers() {
        #expect(AnkerAccountClient.serverBase(for: "US") == AnkerAccountClient.comServer)
        #expect(AnkerAccountClient.serverBase(for: "DE") == AnkerAccountClient.euServer)
        #expect(AnkerAccountClient.serverBase(for: "CN") == AnkerAccountClient.cnServer)
        #expect(AnkerAccountClient.overseasServer(named: "ankerpower-api.anker.com/") == AnkerAccountClient.comServer)
        #expect(AnkerAccountClient.overseasServer(named: "evil.example.com") == nil)
    }

    @Test func parsesTheAccountOutOfALoginReply() throws {
        let account = try AnkerAccountClient.parseAccount([
            "code": 0, "data": ["user_id": "abc", "nick_name": "Desk"],
        ])
        #expect(account == AnkerAccount(userID: "abc", nickname: "Desk"))
        #expect(throws: AnkerLoginError.missingUserID) {
            try AnkerAccountClient.parseAccount(["data": [String: Any]()])
        }
    }

    @Test func encryptsPasswordsWithPKCS7Padding() throws {
        let key = [UInt8](repeating: 7, count: 32)
        let sealed = try AnkerAccountClient.encrypt("hunter2", with: key)
        #expect(Data(base64Encoded: sealed)?.count == 16)
        #expect(throws: AnkerLoginError.malformedResponse) {
            try AnkerAccountClient.encrypt("x", with: [1, 2, 3])
        }
    }

    @Test func validatesChinaPhoneLogins() {
        #expect(AnkerAccountClient.isValidPhoneNumber("13800138000"))
        #expect(!AnkerAccountClient.isValidPhoneNumber("23800138000"))
        #expect(AnkerAccountClient.isValidVerificationCode("123456"))
        #expect(!AnkerAccountClient.isValidVerificationCode("12345a"))
    }
}

@Suite @MainActor struct StoreTests {
    private func makeStore() -> ChargerStore {
        let defaults = UserDefaults(suiteName: "canker.tests.\(UUID().uuidString)")!
        return ChargerStore(defaults: defaults, energyURL: nil)
    }

    @Test func demoModeStreamsTelemetryAndHonoursCommands() async throws {
        let store = makeStore()
        store.enterDemo()
        for _ in 0..<40 where !store.phase.isReady || store.telemetry == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(store.phase == .ready)
        #expect(store.telemetry?.ports.count == 3)

        try await store.send(.portOutput(.c2, on: false))
        #expect(store.port(.c2)?.isOn == false)

        try await store.send(.chargingMode(.standard))
        #expect(store.chargingMode == .standard)

        try await store.send(.setting(.brightness(40)))
        #expect(store.settings?.screenBrightness == 40)

        try await store.send(.setting(.language(.japanese)))
        #expect(store.lastLanguage == .japanese)

        await #expect(throws: CommandError.invalidValue) {
            try await store.send(.customMode(CustomChargingPower(autoExit: false, watts: [140, 140, 0])))
        }
        store.exitDemo()
        #expect(store.telemetry == nil)
    }

    @Test func portControlIsGatedOutsideDemo() async {
        let store = makeStore()
        await #expect(throws: CommandError.notReady) {
            try await store.send(.portOutput(.c1, on: false))
        }
    }

    @Test func normalisesTheAccountID() {
        let store = makeStore()
        store.ownerUserID = "  " + String(repeating: "AB", count: 20) + " "
        #expect(store.ownerUserID == String(repeating: "ab", count: 20))
        #expect(store.hasValidAccount)
    }
}

@Suite @MainActor struct SavedChargerTests {
    private func makeStore() -> ChargerStore {
        ChargerStore(defaults: UserDefaults(suiteName: "canker.tests.\(UUID().uuidString)")!, energyURL: nil)
    }

    @Test func connectingRemembersAndSelectsTheCharger() {
        let store = makeStore()
        let charger = DiscoveredCharger(id: UUID(), name: "ASHDJW-1", rssi: -50, isLikelyCharger: true)
        store.connect(to: charger)
        #expect(store.savedChargers.map(\.id) == [charger.id])
        #expect(store.selectedChargerID == charger.id)
        #expect(store.hasCompletedSetup)
    }

    @Test func renameAndForget() {
        let store = makeStore()
        let first = DiscoveredCharger(id: UUID(), name: "A", rssi: -50, isLikelyCharger: true)
        let second = DiscoveredCharger(id: UUID(), name: "B", rssi: -50, isLikelyCharger: true)
        store.connect(to: first)
        store.connect(to: second)
        let saved = store.savedChargers.first { $0.id == first.id }!
        store.rename(saved, to: "  Desk charger with a very long name indeed  ")
        #expect(store.savedChargers.first { $0.id == first.id }?.nickname == "Desk charger with a very")
        store.forget(store.selectedCharger!)
        #expect(store.savedChargers.map(\.id) == [first.id])
        #expect(store.selectedChargerID == first.id)
    }

    @Test func migratesTheLegacySingleCharger() {
        let defaults = UserDefaults(suiteName: "canker.tests.\(UUID().uuidString)")!
        let id = UUID()
        defaults.set(id.uuidString, forKey: "savedChargerID")
        defaults.set("Old", forKey: "savedChargerName")
        let store = ChargerStore(defaults: defaults, energyURL: nil)
        #expect(store.savedChargers == [SavedCharger(id: id, advertisedName: "Old")])
        #expect(store.selectedChargerID == id)
    }

    @Test func coverPictureIDsAvoidTheShownOne() {
        let jpeg: [UInt8] = [0xFF, 0xD8, 1, 2, 3]
        let id = ChargerStore.mintCoverPictureID(jpeg: jpeg, avoiding: nil)
        #expect(id & 0xFFFF_0000 == 0x0001_0000)
        let avoided = ChargerStore.mintCoverPictureID(jpeg: jpeg, avoiding: UInt16(truncatingIfNeeded: id))
        #expect(avoided != id)
    }

    @Test func demoPushesACover() async throws {
        let store = makeStore()
        store.enterDemo()
        for _ in 0..<40 where !store.phase.isReady { try await Task.sleep(for: .milliseconds(50)) }
        store.pushCover(jpeg: [UInt8](repeating: 7, count: 2000))
        for _ in 0..<100 where store.coverPushIsRunning { try await Task.sleep(for: .milliseconds(50)) }
        guard case .finished(let outcome) = store.coverPush else {
            Issue.record("push did not finish: \(store.coverPush)")
            return
        }
        #expect(outcome.byteCount == 2000)
    }

    @Test func diagnosticsRedactIdentifiers() async throws {
        let store = makeStore()
        store.enterDemo()
        for _ in 0..<40 where store.deviceInfo == nil { try await Task.sleep(for: .milliseconds(50)) }
        let report = store.diagnosticsReport(appVersion: "1", system: "test")
        #expect(report.contains("firmware: v0.0.5.2"))
        #expect(!report.contains("DEMO0000A2687"))
    }
}
