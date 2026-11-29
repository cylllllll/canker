import A2687Protocol
import CoreBluetooth
import Foundation

/// Bluetooth link to an Anker Prime 160W (A2687).
///
/// Everything runs on the main queue: the charger talks at about one frame a
/// second, so there is nothing to gain from a background queue and a lot of
/// concurrency bookkeeping to lose.
///
/// The protocol flow follows Charker's `ChargerSession`
/// (https://github.com/qzz0518/Charker, MIT): negotiate with the static key,
/// derive the session key over ECDH, register the owning account, then arm
/// the realtime stream and keep it alive with a periodic probe.
@MainActor
public final class BLEChargerLink: NSObject, ChargerLink {
    public struct Configuration: Sendable {
        /// The Anker account id the charger is bound to (40 lowercase hex characters).
        public var ownerUserID: String?
        /// Stable per-install pseudonymous id, used only when no account id is set.
        public var clientID: String
        public var countryCode: String
        public var timeZoneRule: String
        public var pollInterval: Duration = .seconds(6)
        public var stageTimeout: Duration = .seconds(8)
        public var replyTimeout: Duration = .seconds(6)
        public var openingBurstSpacing: Duration = .milliseconds(400)
        public var silentSessionTimeout: TimeInterval = 20

        public init(
            ownerUserID: String?, clientID: String,
            countryCode: String = Locale.current.region?.identifier ?? "US",
            timeZoneRule: String = PosixTimeZone.current()
        ) {
            self.ownerUserID = ownerUserID
            self.clientID = clientID
            self.countryCode = countryCode
            self.timeZoneRule = timeZoneRule
        }
    }

    public var onEvent: (@MainActor (LinkEvent) -> Void)?
    public var configuration: Configuration

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var wantsScan = false
    private var target: UUID?
    private var userDisconnected = false
    private var reconnectAttempt = 0
    private var restartAfterDisconnect = false

    private var reassembler = FrameReassembler()
    private var engine: HandshakeEngine?
    private var authFailures = 0
    private var lastSettings: DeviceSettings?
    private var sessionReadyAt: Date?
    private var hasTelemetry = false
    private var identityRejected = false

    private var stageTimer: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var pendingWrites: [CheckedContinuation<Void, Error>] = []
    private var waiters: [UUID: Waiter] = [:]
    private var waitOrder: [UInt16: [UUID]] = [:]
    private var coverTransfer: CoverTransferSession?

    private let serviceUUID = CBUUID(string: A2687.primaryService)
    private let advertisedUUID = CBUUID(string: A2687.advertisedService)
    private let writeUUID = CBUUID(string: A2687.writeCharacteristic)
    private let notifyUUID = CBUUID(string: A2687.notifyCharacteristic)
    private static let nameHints = ["ashdjw", "anker", "prime", "a2687"]
    private static let productTypeA2687: [UInt8] = [0xB4, 0x05]
    private static let restoreIdentifier = "canker.central"

    public init(configuration: Configuration) {
        self.configuration = configuration
        super.init()
    }

    // MARK: - ChargerLink

    public func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionShowPowerAlertKey: true,
            CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier,
        ])
    }

    public func startScanning() {
        wantsScan = true
        scanIfPossible()
    }

    public func stopScanning() {
        wantsScan = false
        central?.stopScan()
        if case .scanning = currentPhase { emit(.phase(.idle)) }
    }

    public func connect(to id: UUID) {
        userDisconnected = false
        target = id
        reconnectAttempt = 0
        reconnectTask?.cancel()
        if let peripheral {
            if peripheral.state == .connected {
                // Wait for the old link to close before opening a fresh one, or
                // its late disconnect callback would tear the new one down.
                restartAfterDisconnect = true
                central?.cancelPeripheralConnection(peripheral)
                return
            }
            central?.cancelPeripheralConnection(peripheral)
            teardown()
        }
        attachTarget()
    }

    public func disconnect() {
        userDisconnected = true
        restartAfterDisconnect = false
        target = nil
        reconnectTask?.cancel()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        teardown()
        emit(.phase(.idle))
    }

    public func perform(_ command: ChargerCommand) async throws {
        guard engine?.stage == .sessionReady else { throw CommandError.notReady }
        switch command {
        case .portOutput(let port, let on):
            let reply = try await send(CommandEncoder.setPortOutput(port, on: on), await: A2687.Opcode.portOutput)
            if let status = reply.typed(A2687.Field.a1)?.scalar, status != 0 {
                throw CommandError.rejected(A2687.Opcode.portOutput, status: UInt8(truncatingIfNeeded: status))
            }
        case .portTimer(let port, let seconds):
            try await sendChecked(CommandEncoder.setPortTimer(port, seconds: seconds), await: A2687.Opcode.portTimer)
        case .chargingMode(let mode):
            try await sendChecked(CommandEncoder.setChargingMode(mode), await: A2687.Opcode.chargingMode)
        case .customMode(let power):
            guard power.isValid else { throw CommandError.invalidValue }
            try await sendChecked(CommandEncoder.setCustomChargingMode(power), await: A2687.Opcode.chargingMode)
        case .setting(let setting):
            if case .brightness(let value) = setting, !(25...100).contains(value) {
                throw CommandError.invalidValue
            }
            try await sendChecked(CommandEncoder.setChargerSetting(setting), await: setting.opcode)
        case .refresh:
            break
        }
        // Read the state back rather than trusting the ACK alone.
        _ = try? await send(CommandEncoder.readAll(), await: A2687.Opcode.realtimeReport)
    }

    // MARK: - Screensaver covers

    public func pushCover(
        jpeg: [UInt8], reference: CoverImageReference,
        onProgress: @escaping @Sendable (CoverTransferProgress) -> Void
    ) async throws -> CoverTransferOutcome {
        guard engine?.stage == .sessionReady else { throw CommandError.notReady }
        guard coverTransfer == nil else { throw CoverTransferError.alreadyRunning }
        // Polling is held for the whole push: a probe interleaved with the
        // slices would race the transfer's own acknowledgements.
        let transfer = CoverTransferSession(link: BLECoverLink(link: self))
        coverTransfer = transfer
        defer { coverTransfer = nil }
        log("cover push: \(jpeg.count) B")
        return try await transfer.push(jpeg: jpeg, as: reference, acknowledgedIrreversible: true, onProgress: onProgress)
    }

    public func cancelCoverPush() {
        guard let coverTransfer else { return }
        Task { await coverTransfer.cancel() }
    }

    public func selectCover(_ reference: CoverImageReference) async throws -> UInt16? {
        guard engine?.stage == .sessionReady else { throw CommandError.notReady }
        return try await CoverTransferSession(link: BLECoverLink(link: self)).select(reference)
    }

    public func readCoverPictureID() async throws -> UInt16? {
        guard engine?.stage == .sessionReady else { throw CommandError.notReady }
        return try await BLECoverLink(link: self).readCoverPictureID()
    }

    func sendWithoutReply(_ message: OutgoingMessage) async throws {
        try await dispatch([message])
    }

    // MARK: - Connection management

    private var currentPhase: ConnectionPhase = .idle

    private func emit(_ event: LinkEvent) {
        if case .phase(let phase) = event {
            guard phase != currentPhase else { return }
            currentPhase = phase
        }
        onEvent?(event)
    }

    private func log(_ text: String) { onEvent?(.log(text)) }

    private func scanIfPossible() {
        guard wantsScan, let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: true,
        ])
        if peripheral == nil { emit(.phase(.scanning)) }
    }

    private func attachTarget() {
        guard let central, central.state == .poweredOn, let target, peripheral == nil else { return }
        let known = central.retrievePeripherals(withIdentifiers: [target]).first
            ?? central.retrieveConnectedPeripherals(withServices: [serviceUUID]).first { $0.identifier == target }
        guard let found = known else {
            // Never seen by this phone's Bluetooth stack: scan until it shows up.
            wantsScan = true
            scanIfPossible()
            return
        }
        attach(found)
    }

    private func attach(_ found: CBPeripheral) {
        peripheral = found
        found.delegate = self
        emit(.phase(.connecting(name: found.name)))
        log("connecting to \(found.identifier)")
        // A pending connect never times out on iOS: it completes whenever the
        // charger comes into range, which is exactly what reconnecting wants.
        central?.connect(found, options: nil)
    }

    private func teardown() {
        cancelTimers()
        peripheral?.delegate = nil
        peripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        engine = nil
        hasTelemetry = false
        sessionReadyAt = nil
        reassembler.reset()
        let writes = pendingWrites
        pendingWrites.removeAll()
        writes.forEach { $0.resume(throwing: CommandError.notReady) }
        failAllWaiters(CommandError.notReady)
    }

    private func cancelTimers() {
        stageTimer?.cancel(); stageTimer = nil
        pollTask?.cancel(); pollTask = nil
        watchdog?.cancel(); watchdog = nil
    }

    private func scheduleReconnect() {
        guard !userDisconnected, target != nil else { return }
        reconnectTask?.cancel()
        let delay = min(30.0, pow(2.0, Double(reconnectAttempt)))
        reconnectAttempt += 1
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.attachTarget()
        }
    }

    private func dropAndReconnect(_ failure: LinkFailure) {
        emit(.phase(.failed(failure)))
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        teardown()
        scheduleReconnect()
    }

    private func isLikelyCharger(_ peripheral: CBPeripheral, _ advertisement: [String: Any]) -> Bool {
        let services = (advertisement[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
            + (advertisement[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? [])
            + Array((advertisement[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]).keys)
        if services.contains(advertisedUUID) || services.contains(serviceUUID) { return true }
        let name = ((advertisement[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "").lowercased()
        if Self.nameHints.contains(where: name.contains) { return true }
        if let data = advertisement[CBAdvertisementDataManufacturerDataKey] as? Data {
            let bytes = [UInt8](data)
            let needle = Self.productTypeA2687
            if bytes.count >= needle.count,
               (0...(bytes.count - needle.count)).contains(where: { Array(bytes[$0..<($0 + needle.count)]) == needle }) {
                return true
            }
        }
        return false
    }

    // MARK: - Handshake

    private func beginHandshake() {
        reassembler.reset()
        authFailures = 0
        lastSettings = nil
        hasTelemetry = false
        identityRejected = false
        var engine = HandshakeEngine(
            clientID: configuration.clientID,
            timeZoneRule: configuration.timeZoneRule,
            countryCode: configuration.countryCode,
            ownerUserID: configuration.ownerUserID.flatMap { $0.isEmpty ? nil : $0 }
        )
        let first = engine.start()
        self.engine = engine
        emit(.phase(.negotiating(engine.stage)))
        emit(.warning(nil))
        Task { try? await dispatch([first]) }
        armStageTimer()
    }

    private func armStageTimer() {
        stageTimer?.cancel()
        guard let engine, engine.stage != .sessionReady else { return }
        let timeout = configuration.stageTimeout
        stageTimer = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            await self?.stageTimedOut()
        }
    }

    private func stageTimedOut() async {
        guard var engine, engine.stage != .sessionReady else { return }
        guard engine.canSkipCurrentStage, let next = try? engine.skipCurrentStage() else {
            log("stage timeout at \(engine.stage)")
            dropAndReconnect(.stageTimedOut(engine.stage))
            return
        }
        log("no ACK during \(engine.stage), continuing")
        self.engine = engine
        await advance(after: next)
    }

    private func advance(after next: [OutgoingMessage]) async {
        guard let engine else { return }
        emit(.phase(engine.stage == .sessionReady ? .ready : .negotiating(engine.stage)))
        emit(.deviceInfo(engine.deviceInfo))
        if !next.isEmpty {
            try? await dispatch(next, spacing: engine.stage == .sessionReady ? configuration.openingBurstSpacing : nil)
        }
        if self.engine?.stage == .sessionReady {
            startPolling()
        } else {
            armStageTimer()
        }
    }

    private func process(_ frame: Frame) async {
        guard var engine else { return }
        let primary: A2687Crypto.Keys
        let fallback: A2687Crypto.Keys?
        if engine.stage > .publicKeyExchange, let session = engine.sessionKeys {
            primary = session
            fallback = .negotiation
        } else {
            primary = .negotiation
            fallback = engine.sessionKeys
        }

        var plaintext: [UInt8]? = frame.payload
        if frame.isEncrypted {
            plaintext = try? A2687Crypto.open(frame.payload, with: primary)
            if plaintext == nil, let fallback { plaintext = try? A2687Crypto.open(frame.payload, with: fallback) }
        }
        guard let plaintext else {
            authFailures += 1
            log(String(format: "0x%04X failed authentication", frame.opcode))
            if authFailures >= 5 { dropAndReconnect(.disconnected(nil)) }
            return
        }
        authFailures = 0
        guard let payload = try? Payload.parse(plaintext) else { return }

        if engine.stage != .sessionReady, frame.isResponse {
            do {
                let next = try engine.handle(opcode: frame.opcode, payload: payload)
                self.engine = engine
                await advance(after: next)
            } catch HandshakeError.deviceRejected(let stage, let status) where engine.canSkipCurrentStage {
                // Hardened firmware refuses an identity it does not know but may
                // keep streaming; carry on read-only and tell the user why.
                log(String(format: "stage %@ rejected status=0x%02X", "\(stage)", Int(status)))
                if stage == .userAuth { identityRejected = true }
                emit(.warning(stage == .userAuth ? .identityRejected : .stageSkipped(stage)))
                guard let next = try? engine.skipCurrentStage() else { return }
                self.engine = engine
                await advance(after: next)
            } catch HandshakeError.deviceRejected(let stage, let status) {
                dropAndReconnect(.deviceRejected(stage, status: status))
            } catch {
                dropAndReconnect(.handshakeFailed(engine.stage))
            }
            return
        }

        var telemetry = TelemetryDecoder.decodeFrame(payload, opcode: frame.opcode)
        if let settings = telemetry.settings {
            lastSettings = settings
        } else {
            telemetry.settings = lastSettings
        }
        if telemetry.hasPortData {
            hasTelemetry = true
            reconnectAttempt = 0
            emit(.telemetry(telemetry))
        }
        resolveWaiter(opcode: frame.opcode, with: payload)
    }

    // MARK: - Polling

    private func startPolling() {
        stageTimer?.cancel()
        sessionReadyAt = Date()
        pollTask?.cancel()
        let interval = configuration.pollInterval
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled else { return }
                tick += 1
                await self.poll(tick: tick)
            }
        }
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                self.checkSilentSession()
            }
        }
    }

    private func poll(tick: Int) async {
        guard engine?.stage == .sessionReady, coverTransfer == nil else { return }
        var messages = [CommandEncoder.realtimeProbe(
            countryCode: configuration.countryCode, ownerUserID: configuration.ownerUserID
        )]
        if tick % 2 == 0 { messages.append(CommandEncoder.readAll()) }
        try? await dispatch(messages)
    }

    private func checkSilentSession() {
        guard !hasTelemetry, let readyAt = sessionReadyAt,
              Date().timeIntervalSince(readyAt) > configuration.silentSessionTimeout else { return }
        sessionReadyAt = nil
        dropAndReconnect(.silentSession(identityRejected: identityRejected))
    }

    // MARK: - Writing

    private func encode(_ message: OutgoingMessage) -> [UInt8]? {
        let keys: A2687Crypto.Keys?
        switch message.encryption {
        case .negotiation: keys = .negotiation
        case .session: keys = engine?.sessionKeys
        }
        guard let keys, let sealed = try? A2687Crypto.seal(message.plaintext, with: keys) else { return nil }
        return PacketCodec.encode(Frame(
            group: message.group, opcode: message.opcode, encrypted: true, response: false, payload: sealed
        ))
    }

    private func dispatch(_ messages: [OutgoingMessage], spacing: Duration? = nil) async throws {
        for (index, message) in messages.enumerated() {
            if index > 0, let spacing { try? await Task.sleep(for: spacing) }
            guard let bytes = encode(message) else { throw CommandError.notReady }
            try await write(bytes)
        }
    }

    private func write(_ bytes: [UInt8]) async throws {
        guard let peripheral, let characteristic = writeCharacteristic else { throw CommandError.notReady }
        let withResponse = characteristic.properties.contains(.write)
        let type: CBCharacteristicWriteType = withResponse ? .withResponse : .withoutResponse
        let limit = peripheral.maximumWriteValueLength(for: type)
        guard bytes.count <= limit else { throw CommandError.valueTooLong(bytes.count, max: limit) }
        if withResponse {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pendingWrites.append(continuation)
                peripheral.writeValue(Data(bytes), for: characteristic, type: .withResponse)
            }
        } else {
            peripheral.writeValue(Data(bytes), for: characteristic, type: .withoutResponse)
        }
    }

    // MARK: - Replies

    private struct Waiter {
        let opcode: UInt16
        var continuation: CheckedContinuation<Payload, Error>?
        var result: Result<Payload, Error>?
    }

    private func sendChecked(_ message: OutgoingMessage, await opcode: UInt16) async throws {
        let reply = try await send(message, await: opcode)
        guard reply.isOK else { throw CommandError.rejected(opcode, status: reply.status ?? 0xFF) }
    }

    func send(
        _ message: OutgoingMessage, await opcode: UInt16, timeout: Duration? = nil
    ) async throws -> Payload {
        let id = UUID()
        waiters[id] = Waiter(opcode: opcode)
        waitOrder[opcode, default: []].append(id)
        do {
            try await dispatch([message])
        } catch {
            removeWaiter(id)
            throw error
        }
        if let result = waiters[id]?.result {
            removeWaiter(id)
            return try result.get()
        }
        let timeout = timeout ?? configuration.replyTimeout
        let timer = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.settle(id, with: .failure(CommandError.timedOut(opcode)))
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            guard var waiter = waiters[id] else {
                continuation.resume(throwing: CommandError.notReady)
                return
            }
            if let result = waiter.result {
                removeWaiter(id)
                continuation.resume(with: result)
                return
            }
            waiter.continuation = continuation
            waiters[id] = waiter
        }
    }

    private func settle(_ id: UUID, with result: Result<Payload, Error>) {
        guard var waiter = waiters[id], waiter.result == nil else { return }
        waitOrder[waiter.opcode]?.removeAll { $0 == id }
        if let continuation = waiter.continuation {
            waiters[id] = nil
            continuation.resume(with: result)
        } else {
            waiter.result = result
            waiters[id] = waiter
        }
    }

    private func removeWaiter(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        waitOrder[waiter.opcode]?.removeAll { $0 == id }
    }

    private func resolveWaiter(opcode: UInt16, with payload: Payload) {
        guard let id = waitOrder[opcode]?.first else { return }
        settle(id, with: .success(payload))
    }

    private func failAllWaiters(_ error: Error) {
        for id in waiters.keys { settle(id, with: .failure(error)) }
        waiters.removeAll()
        waitOrder.removeAll()
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEChargerLink: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if let restored = peripheral {
                // Relaunched by state restoration: pick the session back up.
                if restored.state == .connected {
                    restored.discoverServices([serviceUUID])
                } else {
                    emit(.phase(.connecting(name: restored.name)))
                    central.connect(restored, options: nil)
                }
            } else {
                emit(.phase(.idle))
                attachTarget()
            }
            scanIfPossible()
        case .poweredOff:
            teardown()
            emit(.phase(.bluetoothUnavailable(.poweredOff)))
        case .unauthorized:
            teardown()
            emit(.phase(.bluetoothUnavailable(.unauthorized)))
        case .unsupported:
            emit(.phase(.bluetoothUnavailable(.unsupported)))
        case .resetting:
            teardown()
            emit(.phase(.bluetoothUnavailable(.resetting)))
        default:
            break
        }
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first else { return }
        target = restored.identifier
        peripheral = restored
        restored.delegate = self
        log("restored \(restored.identifier)")
    }

    public func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let likely = isLikelyCharger(peripheral, advertisementData)
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        emit(.discovered(DiscoveredCharger(id: peripheral.identifier, name: name, rssi: RSSI.intValue, isLikelyCharger: likely)))
        if self.peripheral == nil, peripheral.identifier == target {
            attach(peripheral)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == self.peripheral?.identifier else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        emit(.connected(id: peripheral.identifier, name: peripheral.name))
        peripheral.discoverServices([serviceUUID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        teardown()
        emit(.phase(.failed(.disconnected(error?.localizedDescription))))
        scheduleReconnect()
    }

    public func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
    ) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        log("disconnected: \(error?.localizedDescription ?? "clean")")
        teardown()
        if restartAfterDisconnect {
            restartAfterDisconnect = false
            attachTarget()
            return
        }
        if userDisconnected {
            emit(.phase(.idle))
        } else {
            emit(.phase(.failed(.disconnected(error?.localizedDescription))))
            scheduleReconnect()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEChargerLink: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            userDisconnected = true
            central?.cancelPeripheralConnection(peripheral)
            teardown()
            emit(.phase(.failed(.notACharger)))
            return
        }
        peripheral.discoverCharacteristics([writeUUID, notifyUUID], for: service)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == writeUUID { writeCharacteristic = characteristic }
            if characteristic.uuid == notifyUUID { notifyCharacteristic = characteristic }
        }
        guard let notifyCharacteristic, writeCharacteristic != nil else {
            dropAndReconnect(.missingCharacteristics)
            return
        }
        peripheral.setNotifyValue(true, for: notifyCharacteristic)
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?
    ) {
        guard peripheral.identifier == self.peripheral?.identifier,
              characteristic.uuid == notifyUUID, characteristic.isNotifying, error == nil else { return }
        if wantsScan { central?.stopScan(); wantsScan = false }
        beginHandshake()
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier,
              characteristic.uuid == notifyUUID, let value = characteristic.value else { return }
        let frames = reassembler.append([UInt8](value))
        Task {
            for frame in frames { await self.process(frame) }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier, !pendingWrites.isEmpty else { return }
        let continuation = pendingWrites.removeFirst()
        if let error {
            continuation.resume(throwing: CommandError.writeFailed(error.localizedDescription))
        } else {
            continuation.resume()
        }
    }
}

/// Drives ``CoverTransferSession`` over the Bluetooth link.
/// Ported from Charker's `CoverTransferAdapter` (MIT).
struct BLECoverLink: CoverTransferLink {
    let link: BLEChargerLink

    func selectCover(_ image: CoverImageReference) async throws -> Payload {
        try await link.send(CoverCommands.selectCover(image), await: A2687.Opcode.setScreensaver)
    }

    func beginCoverTransfer(_ ticket: CoverTransferTicket) async throws -> Payload {
        try await link.send(CoverCommands.startTransfer(ticket), await: A2687.Opcode.coverTransferStart)
    }

    func send(fill chunk: CoverFillChunk) async throws {
        try await link.sendWithoutReply(
            CoverCommands.transferChunk(sequence: chunk.index, of: chunk.chunkCount, payload: chunk.payload)
        )
    }

    func send(checkpoint chunk: CoverCheckpointChunk, timeout: Duration) async throws -> Payload {
        try await link.send(
            CoverCommands.transferChunk(sequence: chunk.index, of: chunk.chunkCount, payload: chunk.payload),
            await: A2687.Opcode.coverTransferChunk, timeout: timeout
        )
    }

    func readCoverPictureID() async throws -> UInt16? {
        let payload = try await link.send(CommandEncoder.readAll(), await: A2687.Opcode.realtimeReport)
        return Self.coverPictureID(in: payload)
    }

    /// `E1` carries the screensaver state; bytes 2–3 are the picture id shown.
    static func coverPictureID(in payload: Payload) -> UInt16? {
        guard let raw = payload.typed(0xE1)?.payload, raw.count >= 4 else { return nil }
        return UInt16(raw[2]) | UInt16(raw[3]) << 8
    }
}

/// POSIX TZ rule the charger uses to show local time, e.g. `CST-8`.
public enum PosixTimeZone {
    public static func current(_ zone: TimeZone = .current) -> String {
        let offset = zone.secondsFromGMT()
        guard offset != 0 else { return "UTC0" }
        let inverted = -offset
        let hours = inverted / 3600
        let minutes = abs(inverted % 3600) / 60
        let abbreviation = zone.abbreviation()?.prefix(while: { $0.isLetter }) ?? ""
        let name = abbreviation.count >= 3 ? String(abbreviation) : "UTC"
        return minutes == 0 ? "\(name)\(hours)" : String(format: "%@%d:%02d", name, hours, minutes)
    }
}
