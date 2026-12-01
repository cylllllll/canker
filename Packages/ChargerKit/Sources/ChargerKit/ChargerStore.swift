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
    public private(set) var connectedAt: Date?
    public private(set) var samples: [PowerSample] = []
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

    // MARK: Energy

    /// What this device recorded itself.
    public private(set) var energy = EnergyHistory()
    public private(set) var energyWarning: String?
    /// Ledgers other devices recorded, from iCloud.
    public private(set) var remoteEnergy: [EnergyHistory] = []
    private var mergedEnergy: (key: [UInt64], value: EnergyHistory)?

    /// This device's records plus every other device's, for display.
    public var displayEnergy: EnergyHistory {
        guard !remoteEnergy.isEmpty else { return energy }
        let key = [energy.revision] + remoteEnergy.map(\.revision)
        if let mergedEnergy, mergedEnergy.key == key { return mergedEnergy.value }
        let value = EnergyHistory.merged([energy] + remoteEnergy)
        mergedEnergy = (key, value)
        return value
    }

    // MARK: iCloud live data

    /// Set while the readings on screen come from another device through iCloud.
    public private(set) var remoteSource: RemoteLiveSource?

    // MARK: Screensaver push

    public enum CoverPushPhase: Equatable, Sendable {
        case idle
        case running(CoverTransferProgress)
        case finished(CoverTransferOutcome)
        case failed(String)
    }

    public private(set) var coverPush: CoverPushPhase = .idle
    public private(set) var lastCoverReference: CoverImageReference?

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

    /// Whether first-run setup has been completed or skipped.
    public var hasCompletedSetup: Bool {
        didSet { defaults.set(hasCompletedSetup, forKey: Keys.setupDone) }
    }

    /// Every charger connected before, most recent first.
    public private(set) var savedChargers: [SavedCharger] = []
    /// The charger Canker connects to and reconnects to.
    public private(set) var selectedChargerID: UUID?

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
    private let energyStore: EnergyHistoryStore
    private var bleLink: BLEChargerLink?
    private var simulator: SimulatedChargerLink?
    private var link: ChargerLink? { isDemo ? simulator : bleLink }
    private var lastEnergySave = Date.distantPast
    private var coverTask: Task<Void, Never>?

    public static let sampleWindow: TimeInterval = 300

    private enum Keys {
        static let owner = "ownerUserID"
        static let nickname = "accountNickname"
        static let allowPorts = "allowPortControl"
        static let setupDone = "hasCompletedSetup"
        static let savedChargers = "savedChargers"
        static let selected = "selectedChargerID"
        static let legacySavedID = "savedChargerID"
        static let legacySavedName = "savedChargerName"
        static let client = "clientID"
        static let language = "lastLanguage"
        static let allocation = "lastFixedAllocation"
        static let customWatts = "customWatts"
        static let customAutoExit = "customAutoExit"
    }

    public init(defaults: UserDefaults = .standard, energyURL: URL? = EnergyHistoryStore.defaultURL()) {
        self.defaults = defaults
        energyStore = EnergyHistoryStore(url: energyURL)
        ownerUserID = defaults.string(forKey: Keys.owner) ?? ""
        accountNickname = defaults.string(forKey: Keys.nickname)
        allowPortControl = defaults.bool(forKey: Keys.allowPorts)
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

        var saved: [SavedCharger] = []
        if let data = defaults.data(forKey: Keys.savedChargers),
           let decoded = try? JSONDecoder().decode([SavedCharger].self, from: data) {
            saved = decoded
        } else if let legacy = defaults.string(forKey: Keys.legacySavedID).flatMap(UUID.init(uuidString:)) {
            // Migrate the single charger earlier versions remembered.
            saved = [SavedCharger(id: legacy, advertisedName: defaults.string(forKey: Keys.legacySavedName))]
        }
        hasCompletedSetup = defaults.bool(forKey: Keys.setupDone) || !saved.isEmpty
        savedChargers = saved
        selectedChargerID = defaults.string(forKey: Keys.selected).flatMap(UUID.init(uuidString:)) ?? saved.first?.id

        let loaded = energyStore.load()
        energy = loaded.history
        energyWarning = loaded.warning
    }

    // MARK: Lifecycle

    /// Starts Bluetooth and reconnects to the selected charger, if any.
    public func start() {
        guard bleLink == nil else { return }
        let link = BLEChargerLink(configuration: linkConfiguration)
        link.onEvent = { [weak self] event in self?.handle(event) }
        bleLink = link
        link.start()
        if let selectedChargerID, !isDemo { link.connect(to: selectedChargerID) }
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
            remember(id: charger.id, advertisedName: charger.name)
            select(charger.id)
        }
        link?.connect(to: charger.id)
    }

    /// Switches to another saved charger.
    public func switchTo(_ charger: SavedCharger) {
        guard !isDemo else { return }
        if connectedID != charger.id { endConnectionRun() }
        select(charger.id)
        bleLink?.connect(to: charger.id)
    }

    public func reconnect() {
        guard let selectedChargerID, !isDemo else { return }
        bleLink?.connect(to: selectedChargerID)
    }

    public func disconnect() {
        link?.disconnect()
        endConnectionRun()
        clearLiveState()
    }

    public func rename(_ charger: SavedCharger, to nickname: String) {
        guard let index = savedChargers.firstIndex(where: { $0.id == charger.id }) else { return }
        savedChargers[index].nickname = SavedCharger.normalized(nickname)
        persistChargers()
    }

    /// Removes a saved charger and stops reconnecting to it.
    public func forget(_ charger: SavedCharger) {
        if selectedChargerID == charger.id {
            disconnect()
            selectedChargerID = nil
        }
        savedChargers.removeAll { $0.id == charger.id }
        if selectedChargerID == nil { selectedChargerID = savedChargers.first?.id }
        persistChargers()
    }

    public func enterDemo() {
        guard !isDemo else { return }
        bleLink?.disconnect()
        endConnectionRun()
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

    /// Call when the app moves to the background.
    public func flush() { saveEnergy(force: true) }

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

    // MARK: Screensaver push

    /// Pushes a 240×240 JPEG to the charger as its custom screensaver.
    /// Only call after the user has acknowledged that it cannot be deleted.
    public func pushCover(jpeg: [UInt8]) {
        guard let link, phase.isReady, !coverPushIsRunning else { return }
        let chunks = CoverTransfer.chunkCount(forByteCount: jpeg.count)
        coverPush = .running(CoverTransferProgress(stage: .selecting, chunksSent: 0, chunkCount: chunks))
        coverTask = Task { [weak self] in
            guard let self else { return }
            let displayed = try? await link.readCoverPictureID()
            let reference = CoverImageReference(pictureID: Self.mintCoverPictureID(jpeg: jpeg, avoiding: displayed), jpeg: jpeg)
            self.lastCoverReference = reference
            do {
                let outcome = try await link.pushCover(jpeg: jpeg, reference: reference) { [weak self] progress in
                    Task { @MainActor in self?.noteCoverProgress(progress) }
                }
                self.coverPush = .finished(outcome)
                self.appendLog("cover pushed: id \(outcome.pictureID), \(outcome.byteCount) B")
            } catch {
                self.coverPush = .failed(String(describing: error))
                self.appendLog("cover push failed: \(error)")
            }
        }
    }

    /// Asks the charger to show the last pushed cover again.
    public func reselectLastCover() {
        guard let link, let reference = lastCoverReference, !coverPushIsRunning else { return }
        coverPush = .running(CoverTransferProgress(stage: .selecting))
        Task {
            do {
                _ = try await link.selectCover(reference)
                coverPush = .idle
            } catch {
                coverPush = .failed(String(describing: error))
            }
        }
    }

    public func cancelCoverPush() { link?.cancelCoverPush() }

    public func dismissCoverPushResult() {
        guard !coverPushIsRunning else { return }
        coverPush = .idle
    }

    public var coverPushIsRunning: Bool {
        if case .running = coverPush { return true }
        return false
    }

    private func noteCoverProgress(_ progress: CoverTransferProgress) {
        guard case .running(let current) = coverPush, progress.chunksSent >= current.chunksSent else { return }
        coverPush = .running(progress)
    }

    /// Derived from the pixels so pushing the same picture twice reuses one
    /// slot, and kept clear of the small ids the built-in screensavers use.
    static func mintCoverPictureID(jpeg: [UInt8], avoiding displayed: UInt16?) -> UInt32 {
        let low = UInt16(truncatingIfNeeded: CoverTransfer.crc32(jpeg))
        let safeLow = low == displayed ? low &+ 1 : low
        return 0x0001_0000 | UInt32(safeLow)
    }

    // MARK: Energy

    /// Closes the current measurement run, so "this session" starts fresh.
    public func endEnergySession() {
        energy.finishCurrentSession()
        saveEnergy(force: true)
    }

    /// Removes records in a date range, or everything when `interval` is nil.
    public func clearEnergy(in interval: DateInterval?) {
        if let interval {
            guard energy.removeRecords(from: interval.start, to: interval.end) else { return }
            try? energyStore.replaceAfterRemoval(energy)
        } else {
            try? energyStore.clear(&energy)
        }
        saveEnergy(force: true)
    }

    public func energyCSV() -> String { energy.exportCSV() }
    public func energyJSON() -> Data { (try? energy.exportJSON()) ?? Data() }

    // MARK: Diagnostics

    /// A plain-text report for bug reports. Serial number, Bluetooth address
    /// and account id are redacted.
    public func diagnosticsReport(appVersion: String, system: String) -> String {
        var lines = ["# Canker diagnostics", ""]
        let iso = Date.ISO8601FormatStyle(timeZone: .current)
        lines.append("generated: \(Date().formatted(iso))")
        lines.append("app: \(appVersion)")
        lines.append("system: \(system)")
        lines.append("phase: \(phase)")
        lines.append("demo: \(isDemo)")
        lines.append("warning: \(warning.map { "\($0)" } ?? "none")")
        lines.append("account id set: \(hasValidAccount)")
        lines.append("port control allowed: \(allowPortControl)")
        lines.append("saved chargers: \(savedChargers.count)")
        if let info = deviceInfo {
            lines.append("model: \(info.productName ?? "?")")
            lines.append("firmware: \(info.firmwareVersion ?? "?")")
            lines.append("serial: \(Redact.identifier(info.serialNumber))")
            lines.append("mac: \(Redact.mac(info.macAddress))")
        }
        if let settings {
            lines.append("settings: timeout=\(settings.screenTimeout.map(String.init) ?? "-") brightness=\(settings.screenBrightness.map(String.init) ?? "-") mode=\(settings.chargingMode.map(String.init) ?? "-") orientation=\(settings.screenOrientation.map(String.init) ?? "-") gyro=\(settings.gyroscopeEnabled.map { "\($0)" } ?? "-")")
        }
        if let telemetry {
            for port in telemetry.ports {
                lines.append(String(
                    format: "%@: status=%d %.2fV %.2fA %.1fW cable=%@ profile=%@",
                    port.port.label, Int(port.statusCode), port.voltage, port.current, port.power,
                    port.cable?.label ?? "-", port.chargingProfile?.label ?? "-"
                ))
            }
            if !telemetry.unknownFields.isEmpty {
                let ids = telemetry.unknownFields.keys.sorted().map { String(format: "%02X", $0) }.joined(separator: " ")
                lines.append("unknown fields: \(ids)")
            }
        }
        if let notice = energy.skippedCompactionNotice { lines.append("energy: \(notice)") }
        if let energyWarning { lines.append("energy: \(energyWarning)") }
        lines.append("")
        lines.append("## Log")
        for entry in log {
            lines.append("\(entry.date.formatted(iso)) \(entry.text)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: iCloud

    /// The live state to share with other devices: only real, local readings.
    public var publishableSnapshot: LiveSnapshot? {
        guard !isDemo, remoteSource == nil, phase.isReady, let telemetry else { return nil }
        return LiveSnapshot(
            telemetry: telemetry,
            chargerName: selectedCharger?.displayName ?? "Anker Prime 160W",
            firmwareVersion: deviceInfo?.firmwareVersion
        )
    }

    /// Whether remote readings may be shown: nothing local is connected.
    public var canShowRemoteLive: Bool {
        guard !isDemo, !phase.isReady else { return false }
        guard let telemetry, remoteSource == nil else { return true }
        // A local reading left over from a dropped connection.
        return Date().timeIntervalSince(telemetry.receivedAt) > 20
    }

    /// Shows readings another device published. Local Bluetooth data always wins.
    public func applyRemote(_ snapshot: LiveSnapshot, from deviceName: String, updatedAt: Date) {
        guard canShowRemoteLive else { return }
        let telemetry = snapshot.telemetry
        if let last = samples.last, last.date >= telemetry.receivedAt {
            // Same reading as before: only refresh the source.
        } else {
            samples.append(PowerSample(
                date: telemetry.receivedAt,
                ports: A2687.Port.allCases.map { port in telemetry.port(port).map { $0.isOn ? $0.power : 0 } ?? 0 }
            ))
            let cutoff = telemetry.receivedAt.addingTimeInterval(-Self.sampleWindow)
            samples.removeAll { $0.date < cutoff }
        }
        self.telemetry = telemetry
        remoteSource = RemoteLiveSource(deviceName: deviceName, chargerName: snapshot.chargerName, updatedAt: updatedAt)
    }

    /// Drops remote readings, e.g. when they go stale or sync is turned off.
    public func clearRemote() {
        guard remoteSource != nil else { return }
        remoteSource = nil
        telemetry = nil
        samples.removeAll()
    }

    public func setRemoteEnergy(_ histories: [EnergyHistory]) {
        remoteEnergy = histories
    }

    /// Charger nicknames keyed by serial number, the only identity that is
    /// the same on every device (Bluetooth identifiers differ per device).
    public var nicknamesBySerial: [String: String] {
        Dictionary(savedChargers.compactMap { charger in
            charger.serialNumber.flatMap { serial in charger.nickname.isEmpty ? nil : (serial, charger.nickname) }
        }, uniquingKeysWith: { first, _ in first })
    }

    public func applySyncedNicknames(_ nicknames: [String: String]) {
        var changed = false
        for index in savedChargers.indices {
            guard let serial = savedChargers[index].serialNumber,
                  let nickname = nicknames[serial],
                  savedChargers[index].nickname != nickname else { continue }
            savedChargers[index].nickname = SavedCharger.normalized(nickname)
            changed = true
        }
        if changed { persistChargers() }
    }

    // MARK: Derived

    public var settings: DeviceSettings? { telemetry?.settings }

    public var chargingMode: ChargingMode? { settings?.chargingMode.map(ChargingMode.init(code:)) }

    public var totalPower: Double { telemetry?.totalPower ?? 0 }

    public var hasValidAccount: Bool { AnkerAccount.isValidUserID(ownerUserID) }

    public var selectedCharger: SavedCharger? { savedChargers.first { $0.id == selectedChargerID } }

    public func port(_ port: A2687.Port) -> PortTelemetry? { telemetry?.port(port) }

    // MARK: Events

    private func handle(_ event: LinkEvent) {
        switch event {
        case .phase(let phase):
            self.phase = phase
            switch phase {
            case .ready:
                connectedAt = connectedAt ?? Date()
            case .scanning:
                isScanning = true
            case .failed, .idle, .bluetoothUnavailable:
                endConnectionRun()
            default:
                break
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
        case .connected(let id, let name):
            connectedID = id
            if !isDemo { remember(id: id, advertisedName: name) }
        case .deviceInfo(let info):
            deviceInfo = info
            if !isDemo, let id = connectedID { remember(id: id, info: info) }
        case .telemetry(let value):
            if remoteSource != nil {
                remoteSource = nil
                samples.removeAll()
            }
            telemetry = value
            let perPort = A2687.Port.allCases.map { port in
                value.port(port).map { $0.isOn ? $0.power : 0 } ?? 0
            }
            samples.append(PowerSample(date: value.receivedAt, ports: perPort))
            let cutoff = value.receivedAt.addingTimeInterval(-Self.sampleWindow)
            if let first = samples.firstIndex(where: { $0.date >= cutoff }), first > 0 {
                samples.removeFirst(first)
            }
            if !isDemo {
                energy.record(EnergyMeasurement(at: value.receivedAt, totalWatts: value.totalPower, perPortWatts: perPort))
                saveEnergy(force: false)
            }
        case .warning(let warning):
            self.warning = warning
        case .log(let text):
            appendLog(text)
        }
    }

    private func remember(id: UUID, advertisedName: String? = nil, info: DeviceInfo? = nil) {
        var entry: SavedCharger
        if let index = savedChargers.firstIndex(where: { $0.id == id }) {
            entry = savedChargers.remove(at: index)
        } else if let serial = info?.serialNumber,
                  let index = savedChargers.firstIndex(where: { $0.serialNumber == serial }) {
            // Same charger under a new Bluetooth identifier: keep its name.
            entry = savedChargers.remove(at: index)
            entry.id = id
        } else {
            entry = SavedCharger(id: id)
        }
        if let advertisedName { entry.advertisedName = advertisedName }
        if let serial = info?.serialNumber { entry.serialNumber = serial }
        if let firmware = info?.firmwareVersion { entry.firmwareVersion = firmware }
        entry.lastConnectedAt = Date()
        savedChargers.insert(entry, at: 0)
        persistChargers()
    }

    private func select(_ id: UUID) {
        selectedChargerID = id
        defaults.set(id.uuidString, forKey: Keys.selected)
        hasCompletedSetup = true
    }

    private func persistChargers() {
        if let data = try? JSONEncoder().encode(savedChargers) {
            defaults.set(data, forKey: Keys.savedChargers)
        }
        if selectedChargerID == nil {
            defaults.removeObject(forKey: Keys.selected)
        }
    }

    private func endConnectionRun() {
        connectedAt = nil
        guard !isDemo else { return }
        energy.finishCurrentSession()
        saveEnergy(force: true)
    }

    private func clearLiveState() {
        remoteSource = nil
        telemetry = nil
        deviceInfo = nil
        warning = nil
        connectedID = nil
        connectedAt = nil
        samples.removeAll()
        busyPorts.removeAll()
    }

    /// Adds a line to the connection log, which the diagnostics report includes.
    public func noteDiagnostic(_ text: String) { appendLog(text) }

    private func appendLog(_ text: String) {
        log.append(LogEntry(date: Date(), text: text))
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }

    private var linkConfiguration: BLEChargerLink.Configuration {
        BLEChargerLink.Configuration(ownerUserID: hasValidAccount ? ownerUserID : nil, clientID: clientID)
    }

    private func applyLinkConfiguration() {
        guard let bleLink else { return }
        bleLink.configuration = linkConfiguration
        // The identity is only sent during the handshake: start a fresh one.
        if !isDemo, connectedID != nil, let selectedChargerID {
            bleLink.connect(to: selectedChargerID)
        }
    }

    private func saveEnergy(force: Bool) {
        guard force || Date().timeIntervalSince(lastEnergySave) > 60 else { return }
        lastEnergySave = Date()
        do {
            try energyStore.save(energy)
        } catch {
            energyWarning = error.localizedDescription
        }
    }
}
