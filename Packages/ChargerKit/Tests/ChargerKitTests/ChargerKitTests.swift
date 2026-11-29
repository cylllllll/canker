import A2687Protocol
import Foundation
import Testing
@testable import ChargerKit

private func telemetry(at date: Date, watts: [Double], on: [Bool] = [true, true, true]) -> ChargerTelemetry {
    ChargerTelemetry(
        ports: A2687.Port.allCases.map { port in
            PortTelemetry(
                port: port, statusCode: on[port.rawValue] ? 1 : 0,
                voltage: 20, current: watts[port.rawValue] / 20, power: watts[port.rawValue]
            )
        },
        receivedAt: date, sourceOpcode: A2687.Opcode.realtimeReport
    )
}

@Suite struct EnergyLedgerTests {
    @Test func integratesPowerOverTime() {
        var ledger = EnergyLedger()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for second in 0...10 {
            ledger.record(telemetry(at: start.addingTimeInterval(Double(second)), watts: [36, 18, 0]))
        }
        let today = ledger.today(start)
        #expect(abs(today.wattHours[0] - 0.1) < 1e-9)
        #expect(abs(today.wattHours[1] - 0.05) < 1e-9)
        #expect(today.wattHours[2] == 0)
    }

    @Test func ignoresGapsAndPortsThatAreOff() {
        var ledger = EnergyLedger()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        ledger.record(telemetry(at: start, watts: [100, 100, 100], on: [true, false, true]))
        ledger.record(telemetry(at: start.addingTimeInterval(36), watts: [100, 100, 100], on: [true, false, true]))
        #expect(ledger.lifetimeWattHours == 0, "a 36 s gap is an outage, not draw")
        ledger.record(telemetry(at: start.addingTimeInterval(54), watts: [100, 100, 100], on: [true, false, true]))
        let day = ledger.today(start.addingTimeInterval(54))
        #expect(abs(day.wattHours[0] - 0.5) < 1e-9, "18 s at 100 W")
        #expect(day.wattHours[1] == 0)
    }

    @Test func breakRunStartsAFreshIntegration() {
        var ledger = EnergyLedger()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        ledger.record(telemetry(at: start, watts: [60, 0, 0]))
        ledger.breakRun()
        ledger.record(telemetry(at: start.addingTimeInterval(10), watts: [60, 0, 0]))
        #expect(ledger.lifetimeWattHours == 0)
    }

    @Test func recentDaysFillsEmptyDays() {
        let ledger = EnergyLedger()
        let days = ledger.recentDays(7)
        #expect(days.count == 7)
        #expect(days.allSatisfy { $0.total == 0 })
    }

    @Test func roundTripsThroughJSON() throws {
        var ledger = EnergyLedger()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        ledger.record(telemetry(at: start, watts: [10, 0, 0]))
        ledger.record(telemetry(at: start.addingTimeInterval(20), watts: [10, 0, 0]))
        let decoded = try JSONDecoder().decode(EnergyLedger.self, from: JSONEncoder().encode(ledger))
        #expect(decoded.days == ledger.days)
    }
}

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
        return ChargerStore(defaults: defaults, ledgerURL: nil)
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
