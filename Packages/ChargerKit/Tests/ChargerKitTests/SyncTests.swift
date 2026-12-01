import A2687Protocol
import Foundation
import Testing
@testable import ChargerKit

@Suite struct EnergyMergeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func history(from start: Date, minutes: Int, watts: Double) -> EnergyHistory {
        var history = EnergyHistory()
        for minute in 0...minutes {
            history.record(EnergyMeasurement(
                at: start.addingTimeInterval(Double(minute) * 60), totalWatts: watts, perPortWatts: [watts, 0, 0]
            ), calendar: calendar)
        }
        history.finishCurrentSession()
        return history
    }

    @Test func addsDisjointDevices() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let phone = history(from: start, minutes: 30, watts: 60)                       // 30 Wh
        let tablet = history(from: start.addingTimeInterval(3600), minutes: 30, watts: 120) // 60 Wh
        let merged = EnergyHistory.merged([phone, tablet])
        let end = start.addingTimeInterval(4 * 3600)
        #expect(abs(merged.summary(from: nil, to: end).energyWh - 90) < 1e-6)
        #expect(merged.sessionRecords(from: nil, to: end).count == 2)
        #expect(merged.summary(from: nil, to: end).peakWatts == 120)
    }

    @Test func sumsTheSameBucket() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let first = history(from: start, minutes: 10, watts: 60)
        let second = history(from: start.addingTimeInterval(20 * 60), minutes: 10, watts: 60)
        let merged = EnergyHistory.merged([first, second])
        let periods = merged.periods(from: nil, to: start.addingTimeInterval(3600), granularity: .hour, calendar: calendar)
        #expect(periods.count == 1)
        #expect(abs((periods.first?.energyWh ?? 0) - 20) < 1e-6)
    }

    @Test func singleHistoryIsUnchanged() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let only = history(from: start, minutes: 5, watts: 30)
        #expect(EnergyHistory.merged([only]) == only)
    }
}

@Suite struct LiveSnapshotTests {
    @Test func roundTripsThroughJSON() throws {
        let control = PortControl(switchStatus: 1, countdownTaskStatus: 1, countdownTotal: 600, countdownRemaining: 300, cableCode: 2, profileCode: 1)
        let telemetry = ChargerTelemetry(
            ports: [PortTelemetry(port: .c1, statusCode: 1, voltage: 20, current: 3, power: 60,
                                  cable: control.cable, chargingProfile: control.chargingProfile, control: control,
                                  connectedDevice: USBDeviceID(vendorID: 0x05AC, productID: 0x7308))],
            receivedAt: Date(timeIntervalSince1970: 1_800_000_000), sourceOpcode: A2687.Opcode.realtimeReport,
            settings: DeviceSettings(screenBrightness: 80, chargingMode: 1)
        )
        let snapshot = LiveSnapshot(telemetry: telemetry, chargerName: "Desk", firmwareVersion: "v0.0.5.2")
        let decoded = try JSONDecoder().decode(LiveSnapshot.self, from: JSONEncoder().encode(snapshot))
        let rebuilt = decoded.telemetry
        #expect(rebuilt.port(.c1)?.power == 60)
        #expect(rebuilt.port(.c1)?.control == control)
        #expect(rebuilt.port(.c1)?.chargingProfile == .applePD)
        #expect(rebuilt.port(.c1)?.connectedDevice == USBDeviceID(vendorID: 0x05AC, productID: 0x7308))
        #expect(rebuilt.settings?.chargingMode == 1)
        #expect(decoded.chargerName == "Desk")
    }
}

@Suite @MainActor struct RemoteLiveTests {
    private func makeStore() -> ChargerStore {
        ChargerStore(defaults: UserDefaults(suiteName: "canker.tests.\(UUID().uuidString)")!, energyURL: nil)
    }

    private func snapshot(watts: Double, at date: Date = Date()) -> LiveSnapshot {
        LiveSnapshot(
            telemetry: ChargerTelemetry(
                ports: [PortTelemetry(port: .c1, statusCode: 1, voltage: 20, current: watts / 20, power: watts)],
                receivedAt: date, sourceOpcode: A2687.Opcode.realtimeReport
            ),
            chargerName: "Desk", firmwareVersion: nil
        )
    }

    @Test func showsRemoteReadingsWhenNothingIsConnected() {
        let store = makeStore()
        store.applyRemote(snapshot(watts: 42), from: "iPad", updatedAt: Date())
        #expect(store.remoteSource?.deviceName == "iPad")
        #expect(store.totalPower == 42)
        #expect(store.publishableSnapshot == nil, "remote readings are never re-published")
        store.clearRemote()
        #expect(store.telemetry == nil)
    }

    @Test func localDemoWinsOverRemote() async throws {
        let store = makeStore()
        store.enterDemo()
        for _ in 0..<40 where store.telemetry == nil { try await Task.sleep(for: .milliseconds(50)) }
        store.applyRemote(snapshot(watts: 1), from: "iPad", updatedAt: Date())
        #expect(store.remoteSource == nil)
    }

    @Test func remoteEnergyIsCombinedForDisplay() {
        let store = makeStore()
        var other = EnergyHistory()
        let start = Date().addingTimeInterval(-600)
        other.record(EnergyMeasurement(at: start, totalWatts: 60, perPortWatts: [60, 0, 0]))
        other.record(EnergyMeasurement(at: start.addingTimeInterval(60), totalWatts: 60, perPortWatts: [60, 0, 0]))
        store.setRemoteEnergy([other])
        #expect(abs(store.displayEnergy.summary(from: nil, to: Date()).energyWh - 1) < 1e-6)
        #expect(store.energy.summary(from: nil, to: Date()).energyWh == 0, "own ledger is untouched")
    }
}
