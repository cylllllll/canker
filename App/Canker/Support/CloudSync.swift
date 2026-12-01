import ChargerKit
import CloudKit
import Foundation
import Observation
import UIKit

/// Syncs Canker through the user's own iCloud:
///
/// - **Live readings.** The device connected to the charger keeps one
///   `LiveStatus` record up to date; every other device polls it while open
///   and shows the readings read-only.
/// - **Energy history.** Each device uploads the ledger it recorded; the
///   others combine them for display. The charger takes one Bluetooth
///   connection at a time, so ledgers never overlap and simply add up.
/// - **Settings.** Account id, charger names (by serial) and device names go
///   through iCloud key-value storage.
///
/// Everything lives in the private database: nothing is shared with anyone
/// but the same Apple Account.
@MainActor
@Observable
final class CloudSync {
    enum Status: Equatable {
        case off
        case checking
        case available
        case noAccount
        case restricted
        /// Signed in, but the Apple Account needs attention (e.g. re-verification).
        case temporarilyUnavailable
        /// A CloudKit error, with its code and message for diagnosis.
        case failed(String)
    }

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            if isEnabled { Task { await checkAccount() } } else { stopSharing() }
        }
    }
    private(set) var status: Status = .off
    private(set) var lastSyncedAt: Date?
    private(set) var otherDeviceCount = 0

    private weak var store: ChargerStore?
    private weak var deviceNames: DeviceNameBook?
    private var isActive = true
    private var loops: [Task<Void, Never>] = []

    private let deviceID: String
    private let deviceName = UIDevice.current.name
    private var zoneReady = false
    private var lastPublished: (snapshot: LiveSnapshot, at: Date)?
    private var lastEnergyUpload: (revision: UInt64, at: Date)?
    private var energyToken: CKServerChangeToken?
    private var remoteLedgers: [String: EnergyHistory] = [:]
    private var lastSettingsFingerprint = ""

    private static let zoneID = CKRecordZone.ID(zoneName: "Canker", ownerName: CKCurrentUserDefaultName)
    private static let liveID = CKRecord.ID(recordName: "live", zoneID: zoneID)
    /// Remote readings older than this are not shown.
    static let liveLifetime: TimeInterval = 30

    private enum Keys {
        static let enabled = "iCloudSyncEnabled"
        static let deviceID = "iCloudSyncDeviceID"
        static let owner = "ownerUserID"
        static let nickname = "accountNickname"
        static let chargerNames = "chargerNicknames"
        static let deviceNames = "deviceNames"
    }

    init() {
        isEnabled = UserDefaults.standard.object(forKey: Keys.enabled) as? Bool ?? true
        if let id = UserDefaults.standard.string(forKey: Keys.deviceID) {
            deviceID = id
        } else {
            deviceID = UUID().uuidString
            UserDefaults.standard.set(deviceID, forKey: Keys.deviceID)
        }
    }

    private var database: CKDatabase { CKContainer.default().privateCloudDatabase }

    // MARK: Lifecycle

    func start(store: ChargerStore, deviceNames: DeviceNameBook) {
        guard self.store == nil else { return }
        self.store = store
        self.deviceNames = deviceNames
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pullSettings() }
        }
        NotificationCenter.default.addObserver(
            forName: .CKAccountChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { await self?.checkAccount() }
        }
        Task { await checkAccount() }

        loops = [
            Task { [weak self] in
                while !Task.isCancelled {
                    await self?.liveTick()
                    try? await Task.sleep(for: .seconds(3))
                }
            },
            Task { [weak self] in
                while !Task.isCancelled {
                    await self?.energyTick(force: false)
                    self?.pushSettingsIfChanged()
                    try? await Task.sleep(for: .seconds(60))
                }
            },
        ]
    }

    /// Called from the scene phase: polling only runs while the app is open.
    func setActive(_ active: Bool) {
        isActive = active
        if !active {
            Task { await energyTick(force: true) }
        } else if case .failed = status {
            Task { await checkAccount() }
        }
    }

    private var isRunning: Bool { isEnabled && status == .available }

    func checkAccount() async {
        guard isEnabled else { status = .off; return }
        status = .checking
        do {
            switch try await CKContainer.default().accountStatus() {
            case .available:
                status = .available
                NSUbiquitousKeyValueStore.default.synchronize()
                pullSettings()
                await ensureZone()
                await energyTick(force: true)
            case .noAccount: status = .noAccount
            case .restricted: status = .restricted
            case .temporarilyUnavailable: status = .temporarilyUnavailable
            default: status = .failed("accountStatus: couldNotDetermine")
            }
        } catch {
            status = .failed(Self.describe(error))
        }
        store?.noteDiagnostic("iCloud: \(status)")
    }

    /// Saves one record and surfaces its own error: the batch call succeeds
    /// even when the record inside it was rejected.
    private func save(_ record: CKRecord) async throws {
        let (saved, _) = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        for (_, result) in saved { _ = try result.get() }
    }

    /// "CKError 15 serverRejectedRequest — <server's reason>", plus per-item
    /// errors for partial failures: enough to tell causes apart.
    static func describe(_ error: Error) -> String {
        guard let ckError = error as? CKError else { return error.localizedDescription }
        var text = "CKError \(ckError.code.rawValue) \(name(ckError.code))"
        if let server = ckError.userInfo["ServerErrorDescription"] as? String, !server.isEmpty {
            text += " — \(server)"
        } else if let underlying = ckError.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " — \(underlying.domain) \(underlying.code): \(underlying.localizedDescription)"
        }
        if let items = ckError.partialErrorsByItemID, !items.isEmpty {
            text += " [" + items.values.map { describe($0) }.joined(separator: "; ") + "]"
        }
        return text
    }

    private static func name(_ code: CKError.Code) -> String {
        switch code {
        case .badContainer: "badContainer"
        case .badDatabase: "badDatabase"
        case .serverRejectedRequest: "serverRejectedRequest"
        case .permissionFailure: "permissionFailure"
        case .notAuthenticated: "notAuthenticated"
        case .invalidArguments: "invalidArguments"
        case .zoneNotFound: "zoneNotFound"
        case .unknownItem: "unknownItem"
        case .partialFailure: "partialFailure"
        case .missingEntitlement: "missingEntitlement"
        case .quotaExceeded: "quotaExceeded"
        case .serverRecordChanged: "serverRecordChanged"
        case .incompatibleVersion: "incompatibleVersion"
        case .constraintViolation: "constraintViolation"
        case .limitExceeded: "limitExceeded"
        case .assetFileNotFound: "assetFileNotFound"
        case .managedAccountRestricted: "managedAccountRestricted"
        default: "code"
        }
    }

    private func stopSharing() {
        status = .off
        store?.clearRemote()
        store?.setRemoteEnergy([])
        otherDeviceCount = 0
    }

    private func ensureZone() async {
        guard !zoneReady else { return }
        do {
            let (saved, _) = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zoneID)], deleting: [])
            for (_, result) in saved { _ = try result.get() }
            zoneReady = true
        } catch {
            status = .failed("zone: " + Self.describe(error))
            store?.noteDiagnostic("iCloud zone setup failed: \(Self.describe(error))")
        }
    }

    // MARK: Live readings

    private func liveTick() async {
        guard isRunning, zoneReady, let store else { return }
        if let snapshot = store.publishableSnapshot {
            await publish(snapshot)
        } else if isActive, store.canShowRemoteLive {
            await fetchLive()
        }
    }

    private func publish(_ snapshot: LiveSnapshot) async {
        let now = Date()
        // Skip unchanged readings, but refresh at least every 15 s so viewers
        // can tell the source is still connected.
        if let last = lastPublished,
           now.timeIntervalSince(last.at) < 15,
           last.snapshot.ports == snapshot.ports, last.snapshot.settings == snapshot.settings {
            return
        }
        guard let payload = try? JSONEncoder().encode(snapshot) else { return }
        let record = CKRecord(recordType: "LiveStatus", recordID: Self.liveID)
        record["payload"] = payload as NSData
        record["deviceID"] = deviceID as NSString
        record["deviceName"] = deviceName as NSString
        record["updatedAt"] = now as NSDate
        do {
            try await save(record)
            lastPublished = (snapshot, now)
            lastSyncedAt = now
        } catch {
            noteFailure(error, during: "publish live")
        }
    }

    private func fetchLive() async {
        guard let store else { return }
        do {
            let record = try await database.record(for: Self.liveID)
            guard let source = record["deviceID"] as? String, source != deviceID,
                  let updatedAt = record["updatedAt"] as? Date,
                  Date().timeIntervalSince(updatedAt) < Self.liveLifetime,
                  let payload = record["payload"] as? Data,
                  let snapshot = try? JSONDecoder().decode(LiveSnapshot.self, from: payload) else {
                store.clearRemote()
                return
            }
            store.applyRemote(snapshot, from: record["deviceName"] as? String ?? "iCloud", updatedAt: updatedAt)
            lastSyncedAt = Date()
        } catch let error as CKError where error.code == .unknownItem {
            store.clearRemote()
        } catch {
            noteFailure(error, during: "read live")
        }
    }

    // MARK: Energy history

    private func energyTick(force: Bool) async {
        guard isRunning, zoneReady, let store else { return }
        await uploadEnergy(store.energy, force: force)
        await fetchEnergy()
    }

    private func uploadEnergy(_ energy: EnergyHistory, force: Bool) async {
        if let last = lastEnergyUpload {
            if last.revision == energy.revision { return }
            if !force, Date().timeIntervalSince(last.at) < 300 { return }
        }
        guard !energy.hourly.isEmpty || !energy.sessions.isEmpty || energy.activeSession != nil,
              let data = try? JSONEncoder().encode(energy) else { return }
        let file = FileManager.default.temporaryDirectory.appending(path: "energy-\(deviceID).json")
        do {
            try data.write(to: file, options: .atomic)
            let record = CKRecord(recordType: "EnergyLedger", recordID: CKRecord.ID(recordName: "energy-\(deviceID)", zoneID: Self.zoneID))
            record["ledger"] = CKAsset(fileURL: file)
            record["deviceID"] = deviceID as NSString
            record["deviceName"] = deviceName as NSString
            record["updatedAt"] = Date() as NSDate
            try await save(record)
            lastEnergyUpload = (energy.revision, Date())
            lastSyncedAt = Date()
        } catch {
            noteFailure(error, during: "upload energy")
        }
    }

    private func fetchEnergy() async {
        guard let store else { return }
        do {
            var token = energyToken
            var more = true
            while more {
                let changes = try await database.recordZoneChanges(inZoneWith: Self.zoneID, since: token)
                for (_, result) in changes.modificationResultsByID {
                    guard let record = try? result.get().record, record.recordType == "EnergyLedger",
                          let source = record["deviceID"] as? String, source != deviceID,
                          let url = (record["ledger"] as? CKAsset)?.fileURL,
                          let data = try? Data(contentsOf: url),
                          let ledger = try? JSONDecoder().decode(EnergyHistory.self, from: data) else { continue }
                    remoteLedgers[source] = ledger
                }
                for deletion in changes.deletions where deletion.recordID.recordName.hasPrefix("energy-") {
                    remoteLedgers[String(deletion.recordID.recordName.dropFirst("energy-".count))] = nil
                }
                token = changes.changeToken
                more = changes.moreComing
            }
            energyToken = token
            otherDeviceCount = remoteLedgers.count
            store.setRemoteEnergy(Array(remoteLedgers.values))
        } catch let error as CKError where error.code == .changeTokenExpired {
            energyToken = nil
        } catch {
            noteFailure(error, during: "fetch energy")
        }
    }

    // MARK: Settings

    private var settingsFingerprint: String {
        guard let store, let deviceNames else { return "" }
        return [store.ownerUserID, store.accountNickname ?? "",
                store.nicknamesBySerial.sorted { $0.key < $1.key }.description,
                deviceNames.names.sorted { $0.key < $1.key }.description].joined(separator: "|")
    }

    private func pushSettingsIfChanged() {
        guard isRunning, let store, let deviceNames else { return }
        let fingerprint = settingsFingerprint
        guard fingerprint != lastSettingsFingerprint else { return }
        let kv = NSUbiquitousKeyValueStore.default
        if store.hasValidAccount { kv.set(store.ownerUserID, forKey: Keys.owner) }
        if let nickname = store.accountNickname { kv.set(nickname, forKey: Keys.nickname) }
        let mergedChargers = (kv.dictionary(forKey: Keys.chargerNames) as? [String: String] ?? [:])
            .merging(store.nicknamesBySerial) { _, local in local }
        kv.set(mergedChargers, forKey: Keys.chargerNames)
        let mergedDevices = (kv.dictionary(forKey: Keys.deviceNames) as? [String: String] ?? [:])
            .merging(deviceNames.names) { _, local in local }
        kv.set(mergedDevices, forKey: Keys.deviceNames)
        kv.synchronize()
        lastSettingsFingerprint = fingerprint
    }

    private func pullSettings() {
        guard isEnabled, let store, let deviceNames else { return }
        let kv = NSUbiquitousKeyValueStore.default
        if let owner = kv.string(forKey: Keys.owner), AnkerAccount.isValidUserID(owner), owner != store.ownerUserID {
            store.ownerUserID = owner
            store.accountNickname = kv.string(forKey: Keys.nickname)
        }
        if let chargers = kv.dictionary(forKey: Keys.chargerNames) as? [String: String] {
            store.applySyncedNicknames(chargers)
        }
        if let devices = kv.dictionary(forKey: Keys.deviceNames) as? [String: String] {
            deviceNames.merge(devices)
        }
        lastSettingsFingerprint = settingsFingerprint
    }

    // MARK: Errors

    private func noteFailure(_ error: Error, during operation: String) {
        let detail = "\(operation): \(Self.describe(error))"
        store?.noteDiagnostic("iCloud \(detail)")
        guard let ckError = error as? CKError else { return }
        switch ckError.code {
        case .notAuthenticated: status = .noAccount
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy, .partialFailure:
            break // transient; the next tick retries
        case .zoneNotFound, .userDeletedZone:
            zoneReady = false
            Task { await ensureZone() }
        default:
            status = .failed(detail)
        }
    }

    /// Re-checks the account and recreates the zone, e.g. from a Retry button.
    func retry() {
        zoneReady = false
        Task { await checkAccount() }
    }
}
