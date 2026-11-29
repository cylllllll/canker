import A2687Protocol
import Foundation

/// A pretend 160W charger, so the interface can be explored without hardware.
/// It honours every command the real link accepts.
@MainActor
public final class SimulatedChargerLink: ChargerLink {
    public static let deviceID = UUID(uuidString: "00000000-0000-0000-0000-0000A2687000")!

    public var onEvent: (@MainActor (LinkEvent) -> Void)?

    private var ticker: Task<Void, Never>?
    private var portOn: [Bool] = [true, true, true]
    private var timers: [(total: UInt32, endsAt: Date)?] = [nil, nil, nil]
    private var settings = DeviceSettings(
        screenTimeout: ScreenTimeout.oneMinute.rawValue, screenBrightness: 80,
        chargingMode: ChargingMode.ai.code, screenOrientation: 0, gyroscopeEnabled: true
    )
    private var custom = CustomChargingPower(autoExit: false, watts: [100, 45, 15])
    private var phaseOffset = Double.random(in: 0...10)

    /// Simulated loads: a laptop on C1, a phone on C2, earbuds on C3.
    private let loads: [(volts: Double, watts: Double, wobble: Double)] = [
        (20, 62, 6), (9, 18, 3), (5, 2.4, 0.4),
    ]

    public init() {}

    public func start() {
        onEvent?(.phase(.idle))
    }

    public func startScanning() {
        onEvent?(.phase(.scanning))
        onEvent?(.discovered(DiscoveredCharger(
            id: Self.deviceID, name: "Anker Prime 160W (Demo)", rssi: -48, isLikelyCharger: true
        )))
    }

    public func stopScanning() {}

    public func connect(to id: UUID) {
        ticker?.cancel()
        ticker = Task { [weak self] in
            guard let self else { return }
            self.onEvent?(.phase(.connecting(name: "Anker Prime 160W (Demo)")))
            self.onEvent?(.connected(id: Self.deviceID, name: "Anker Prime 160W (Demo)"))
            for stage in HandshakeStage.allCases where stage > .idle && stage < .sessionReady {
                try? await Task.sleep(for: .milliseconds(90))
                self.onEvent?(.phase(.negotiating(stage)))
            }
            self.onEvent?(.deviceInfo(DeviceInfo(
                productName: "A2687", firmwareVersion: "v0.0.5.2",
                serialNumber: "DEMO0000A2687", macAddress: "00:00:00:00:00:00"
            )))
            self.onEvent?(.phase(.ready))
            while !Task.isCancelled {
                self.emitTelemetry()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    public func disconnect() {
        ticker?.cancel()
        ticker = nil
        onEvent?(.phase(.idle))
    }

    public func perform(_ command: ChargerCommand) async throws {
        try await Task.sleep(for: .milliseconds(250))
        switch command {
        case .portOutput(let port, let on):
            portOn[port.rawValue] = on
            if !on { timers[port.rawValue] = nil }
        case .portTimer(let port, let seconds):
            timers[port.rawValue] = seconds == 0 ? nil : (seconds, Date().addingTimeInterval(TimeInterval(seconds)))
        case .chargingMode(let mode):
            settings.chargingMode = mode.code
        case .customMode(let power):
            guard power.isValid else { throw CommandError.invalidValue }
            custom = power
            settings.chargingMode = ChargingMode.custom.code
        case .setting(let setting):
            switch setting {
            case .brightness(let value):
                guard (25...100).contains(value) else { throw CommandError.invalidValue }
                settings.screenBrightness = value
            case .screenTimeout(let value): settings.screenTimeout = value.rawValue
            case .orientation(let value): settings.screenOrientation = value.rawValue
            case .gyroscope(let value): settings.gyroscopeEnabled = value
            case .language, .fixedAllocation: break
            }
        case .refresh:
            break
        }
        emitTelemetry()
    }

    // MARK: Screensaver covers

    private var coverCancelled = false
    private var shownCover: UInt16 = 0

    public func pushCover(
        jpeg: [UInt8], reference: CoverImageReference,
        onProgress: @escaping @Sendable (CoverTransferProgress) -> Void
    ) async throws -> CoverTransferOutcome {
        let plan = try CoverTransferSchedule(jpeg: jpeg)
        coverCancelled = false
        let count = plan.chunkCount
        onProgress(CoverTransferProgress(stage: .selecting, chunksSent: 0, chunkCount: count))
        try await Task.sleep(for: .milliseconds(300))
        onProgress(CoverTransferProgress(stage: .starting, chunksSent: 0, chunkCount: count))
        for index in 1...count {
            if coverCancelled { throw CoverTransferError.cancelled(chunksSent: index - 1, chunkCount: count) }
            try await Task.sleep(for: .milliseconds(25))
            onProgress(CoverTransferProgress(stage: .sending, chunksSent: index, chunkCount: count))
        }
        onProgress(CoverTransferProgress(stage: .verifying, chunksSent: count, chunkCount: count))
        try await Task.sleep(for: .milliseconds(400))
        let before = shownCover
        shownCover = reference.reportedID
        onProgress(CoverTransferProgress(stage: .finished, chunksSent: count, chunkCount: count))
        return CoverTransferOutcome(
            pictureID: reference.pictureID, byteCount: jpeg.count, chunkCount: count,
            selectStatus: 0x11, indexedCheckpoints: plan.checkpointCount, checkpointCount: plan.checkpointCount,
            reportedPictureID: shownCover, verification: .witnessed(before: before)
        )
    }

    public func cancelCoverPush() { coverCancelled = true }

    public func selectCover(_ reference: CoverImageReference) async throws -> UInt16? {
        try await Task.sleep(for: .milliseconds(200))
        shownCover = reference.reportedID
        return shownCover
    }

    public func readCoverPictureID() async throws -> UInt16? { shownCover }

    private func emitTelemetry() {
        let now = Date()
        let t = now.timeIntervalSince1970 / 7 + phaseOffset
        var ports: [PortTelemetry] = []
        for port in A2687.Port.allCases {
            let i = port.rawValue
            if let timer = timers[i], timer.endsAt <= now {
                timers[i] = nil
                portOn[i] = false
            }
            let load = loads[i]
            var watts = max(0, load.watts + sin(t + Double(i) * 1.7) * load.wobble)
            if settings.chargingMode == ChargingMode.custom.code {
                watts = min(watts, Double(custom.watts[i]))
            }
            let on = portOn[i]
            let volts = on && watts > 0 ? load.volts + Double.random(in: -0.04...0.04) : 0
            let amps = volts > 0 ? watts / volts : 0
            let remaining = timers[i].map { UInt32(max(0, $0.endsAt.timeIntervalSince(now))) } ?? 0
            let control = PortControl(
                switchStatus: on ? 1 : 0,
                countdownTaskStatus: timers[i] == nil ? 0 : 1,
                countdownTotal: timers[i]?.total ?? 0,
                countdownRemaining: remaining,
                cableCode: [0x02, 0x01, 0x00][i],
                profileCode: [0x00, 0x01, 0x00][i]
            )
            ports.append(PortTelemetry(
                port: port, statusCode: on ? 1 : 0,
                voltage: volts, current: amps, power: on ? watts : 0,
                cable: control.cable,
                chargingProfile: on && watts > 0 ? control.chargingProfile : nil,
                control: control,
                connectedDevice: [USBDeviceID(vendorID: 0x05AC, productID: 0x7308), nil, nil][i]
            ))
        }
        onEvent?(.telemetry(ChargerTelemetry(
            ports: ports, receivedAt: now, sourceOpcode: A2687.Opcode.realtimeReport, settings: settings
        )))
    }
}
