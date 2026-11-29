import A2687Protocol
import Foundation
import Observation

/// The single source of truth the interface binds to.
@MainActor
@Observable
public final class ChargerStore {
    // MARK: Live state

    public private(set) var phase: ConnectionPhase = .idle
    public private(set) var discovered: [DiscoveredCharger] = []
    public private(set) var telemetry: ChargerTelemetry?
    public private(set) var deviceInfo: DeviceInfo?
    public private(set) var warning: LinkWarning?
    public private(set) var connectedID: UUID?
    public private(set) var samples: [PowerSample] = []
    public private(set) var ledger = EnergyLedger()
    public private(set) var log: [LogEntry] = []
    public private(set) var isDemo = false
    public private(set) var isScanning = false
    /// Ports with a write in flight, so their controls can show progress.
    public private(set) var busyPorts: Set<Int> = []
    public private(set) var isSendingSetting = false

    public struct LogEntry: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public let date: Date
        public let text: String
    }

    // MARK: Preferences

    public var ownerUserID: String {
        didSet {
            let normalized = ownerUserID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard normalized == ownerUserID else { ownerUserID = normalized; return }
            defaults.set(ownerUserID, forKey: Keys.owner)
            applyLinkConfiguration()
        }
    }

    public var accountNickname: String? {
        didSet { defaults.set(accountNickname, forKey: Keys.nickname) }
    }

    /// Port on/off and countdowns cut power to whatever is plugged in, so they
    /// stay off until the user opts in.
    public var allowPortControl: Bool {
        didSet { defaults.set(allowPortControl, forKey: Keys.allowPorts) }
    }

    public private(set) var savedChargerID: UUID?
    public private(set) var savedChargerName: String?

    /// The charger does not report these back, so the last value sent is remembered.
    public var lastLanguage: DeviceLanguage? {
        didSet { defaults.set(lastLanguage.map { Int($0.rawValue) }, forKey: Keys.language) }
    }
    public var lastFixedAllocation: FixedAllocation? {
        didSet { defaults.set(lastFixedAllocation.map { Int($0.rawValue) }, forKey: Keys.allocation) }
    }
    public var customPower: CustomChargingPower {
        didSet {
            defaults.set(customPower.watts.map(Int.init), forKey: Keys.customWatts)
            defaults.set(customPower.autoExit, forKey: Keys.customAutoExit)
        }
    }

    public let clientID: String

    // MARK: Plumbing

    private let defaults: UserDefaults
    private let ledgerURL: URL?
    private var bleLink: BLEChargerLink?
    private var simulator: SimulatedChargerLink?
    private var link: ChargerLink? { isDemo ? simulator : bleLink }
    private var lastLedgerSave = Date.distantPast

    public static let sampleWindow: TimeInterval = 300

    private enum Keys {
        static let owner = "ownerUserID"
        static let nickname = "accountNickname"
        static let allowPorts = "allowPortControl"
        static let savedID = "savedChargerID"
        static let savedName = "savedChargerName"
        static let client = "clientID"
        static let language = "lastLanguage"
        static let allocation = "lastFixedAllocation"
        static let customWatts = "customWatts"
        static let customAutoExit = "customAutoExit"
    }

    public init(defaults: UserDefaults = .standard, ledgerURL: URL? = ChargerStore.defaultLedgerURL) {
        self.defaults = defaults
        self.ledgerURL = ledgerURL
        ownerUserID = defaults.string(forKey: Keys.owner) ?? ""
        accountNickname = defaults.string(forKey: Keys.nickname)
        allowPortControl = defaults.bool(forKey: Keys.allowPorts)
        savedChargerID = defaults.string(forKey: Keys.savedID).flatMap(UUID.init(uuidString:))
        savedChargerName = defaults.string(forKey: Keys.savedName)
        lastLanguage = (defaults.object(forKey: Keys.language) as? Int).flatMap { DeviceLanguage(rawValue: UInt8($0)) }
        lastFixedAllocation = (defaults.object(forKey: Keys.allocation) as? Int).flatMap { FixedAllocation(rawValue: UInt8($0)) }
        let watts = (defaults.array(forKey: Keys.customWatts) as? [Int])?.map { UInt8(clamping: $0) } ?? [100, 45, 15]
        customPower = CustomChargingPower(autoExit: defaults.bool(forKey: Keys.customAutoExit), watts: watts.count == 3 ? watts : [100, 45, 15])
        if let existing = defaults.string(forKey: Keys.client) {
            clientID = existing
        } else {
            clientID = (0..<20).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
            defaults.set(clientID, forKey: Keys.client)
        }
        if let ledgerURL, let data = try? Data(contentsOf: ledgerURL),
           let saved = try? JSONDecoder().decode(EnergyLedger.self, from: data) {
            ledger = saved
        }
    }

    public nonisolated static var defaultLedgerURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "EnergyLedger.json")
    }

    // MARK: Lifecycle

    /// Starts Bluetooth and reconnects to the remembered charger, if any.
    public func start() {
        guard bleLink == nil else { return }
        let link = BLEChargerLink(configuration: linkConfiguration)
        link.onEvent = { [weak self] event in self?.handle(event) }
        bleLink = link
        link.start()
        if let savedChargerID { link.connect(to: savedChargerID) }
    }

    public func startScanning() {
        discovered.removeAll()
        isScanning = true
        link?.startScanning()
    }

    public func stopScanning() {
        isScanning = false
        link?.stopScanning()
    }

    public func connect(to charger: DiscoveredCharger) {
        stopScanning()
        if !isDemo {
            savedChargerID = charger.id
            savedChargerName = charger.name
            defaults.set(charger.id.uuidString, forKey: Keys.savedID)
            defaults.set(charger.name, forKey: Keys.savedName)
        }
        link?.connect(to: charger.id)
    }

    public func reconnect() {
        guard let savedChargerID, !isDemo else { return }
        bleLink?.connect(to: savedChargerID)
    }

    public func disconnect() {
        link?.disconnect()
        clearLiveState()
    }

    /// Disconnects and stops reconnecting to the saved charger.
    public func forgetCharger() {
        disconnect()
        savedChargerID = nil
        savedChargerName = nil
        defaults.removeObject(forKey: Keys.savedID)
        defaults.removeObject(forKey: Keys.savedName)
    }

    public func enterDemo() {
        guard !isDemo else { return }
        bleLink?.disconnect()
        clearLiveState()
        let simulator = SimulatedChargerLink()
        simulator.onEvent = { [weak self] event in self?.handle(event) }
        self.simulator = simulator
        isDemo = true
        simulator.start()
        simulator.connect(to: SimulatedChargerLink.deviceID)
    }

    public func exitDemo() {
        guard isDemo else { return }
        simulator?.disconnect()
        simulator = nil
        isDemo = false
        clearLiveState()
        reconnect()
    }

    public func resetEnergyHistory() {
        ledger.reset()
        saveLedger(force: true)
    }

    // MARK: Commands

    public func send(_ command: ChargerCommand) async throws {
        guard let link, phase.isReady else { throw CommandError.notReady }
        if command.affectsPortPower, !allowPortControl, !isDemo { throw CommandError.portControlDisabled }
        let port: Int?
        switch command {
        case .portOutput(let p, _), .portTimer(let p, _): port = p.rawValue
        default: port = nil
        }
        if let port { busyPorts.insert(port) } else { isSendingSetting = true }
        defer { if let port { busyPorts.remove(port) } else { isSendingSetting = false } }
        do {
            try await link.perform(command)
            appendLog("sent \(command)")
            switch command {
            case .setting(.language(let language)): lastLanguage = language
            case .setting(.fixedAllocation(let allocation)): lastFixedAllocation = allocation
            case .customMode(let power): customPower = power
            default: break
            }
        } catch {
            appendLog("\(command) failed: \(error)")
            throw error
        }
    }

    // MARK: Derived

    public var settings: DeviceSettings? { telemetry?.settings }

    public var chargingMode: ChargingMode? { settings?.chargingMode.map(ChargingMode.init(code:)) }

    public var totalPower: Double { telemetry?.totalPower ?? 0 }

    public var hasValidAccount: Bool { AnkerAccount.isValidUserID(ownerUserID) }

    public func port(_ port: A2687.Port) -> PortTelemetry? { telemetry?.port(port) }

    // MARK: Events

    private func handle(_ event: LinkEvent) {
        switch event {
        case .phase(let phase):
            self.phase = phase
            switch phase {
            case .ready: break
            case .scanning: isScanning = true
            case .failed, .idle, .bluetoothUnavailable:
                ledger.breakRun()
                saveLedger(force: true)
            default: break
            }
        case .discovered(let charger):
            if let index = discovered.firstIndex(where: { $0.id == charger.id }) {
                discovered[index] = charger
            } else {
                discovered.append(charger)
            }
            discovered.sort { lhs, rhs in
                lhs.isLikelyCharger != rhs.isLikelyCharger ? lhs.isLikelyCharger : lhs.rssi > rhs.rssi
            }
        case .connected(let id, _):
            connectedID = id
        case .deviceInfo(let info):
            deviceInfo = info
        case .telemetry(let value):
            telemetry = value
            samples.append(PowerSample(
                date: value.receivedAt,
                ports: A2687.Port.allCases.map { port in
                    value.port(port).map { $0.isOn ? $0.power : 0 } ?? 0
                }
            ))
            let cutoff = value.receivedAt.addingTimeInterval(-Self.sampleWindow)
            if let first = samples.firstIndex(where: { $0.date >= cutoff }), first > 0 {
                samples.removeFirst(first)
            }
            if !isDemo {
                ledger.record(value)
                saveLedger(force: false)
            }
        case .warning(let warning):
            self.warning = warning
        case .log(let text):
            appendLog(text)
        }
    }

    private func clearLiveState() {
        telemetry = nil
        deviceInfo = nil
        warning = nil
        connectedID = nil
        samples.removeAll()
        busyPorts.removeAll()
        ledger.breakRun()
    }

    private func appendLog(_ text: String) {
        log.append(LogEntry(date: Date(), text: text))
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }

    private var linkConfiguration: BLEChargerLink.Configuration {
        BLEChargerLink.Configuration(
            ownerUserID: hasValidAccount ? ownerUserID : nil,
            clientID: clientID
        )
    }

    private func applyLinkConfiguration() {
        guard let bleLink else { return }
        bleLink.configuration = linkConfiguration
        // The identity is only sent during the handshake: start a fresh one.
        if !isDemo, connectedID != nil, let savedChargerID {
            bleLink.connect(to: savedChargerID)
        }
    }

    private func saveLedger(force: Bool) {
        guard let ledgerURL, force || Date().timeIntervalSince(lastLedgerSave) > 60 else { return }
        lastLedgerSave = Date()
        try? FileManager.default.createDirectory(at: ledgerURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(ledger) {
            try? data.write(to: ledgerURL, options: .atomic)
        }
    }

    /// Call when the app moves to the background.
    public func flush() { saveLedger(force: true) }
}
