import A2687Protocol
import Foundation

/// Where the link to the charger currently stands.
public enum ConnectionPhase: Equatable, Sendable {
    case idle
    case bluetoothUnavailable(BluetoothAvailability)
    case scanning
    case connecting(name: String?)
    case negotiating(HandshakeStage)
    case ready
    case failed(LinkFailure)

    public var isReady: Bool { self == .ready }

    public var isBusy: Bool {
        switch self {
        case .connecting, .negotiating: return true
        default: return false
        }
    }
}

public enum BluetoothAvailability: Equatable, Sendable {
    case poweredOff
    case unauthorized
    case unsupported
    case resetting
}

/// Why a connection attempt or a session ended. The app turns these into text.
public enum LinkFailure: Error, Equatable, Sendable {
    case notACharger
    case missingCharacteristics
    case stageTimedOut(HandshakeStage)
    case deviceRejected(HandshakeStage, status: UInt8)
    case handshakeFailed(HandshakeStage)
    case silentSession(identityRejected: Bool)
    case disconnected(String?)
}

/// Errors thrown by charger commands.
public enum CommandError: Error, Equatable, Sendable {
    case notReady
    case portControlDisabled
    case valueTooLong(Int, max: Int)
    case writeFailed(String)
    case timedOut(UInt16)
    case rejected(UInt16, status: UInt8)
    case invalidValue
}

/// A charger seen while scanning.
public struct DiscoveredCharger: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String?
    public var rssi: Int
    /// True when the advertisement carries something that points at an A2687.
    public var isLikelyCharger: Bool
    public var lastSeen: Date

    public init(id: UUID, name: String?, rssi: Int, isLikelyCharger: Bool, lastSeen: Date = Date()) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.isLikelyCharger = isLikelyCharger
        self.lastSeen = lastSeen
    }
}

/// Every write the app can send to the charger.
public enum ChargerCommand: Equatable, Sendable {
    case portOutput(A2687.Port, on: Bool)
    /// Auto-off countdown in seconds; zero cancels it.
    case portTimer(A2687.Port, seconds: UInt32)
    case chargingMode(ChargingMode)
    case customMode(CustomChargingPower)
    case setting(ChargerSetting)
    case refresh

    /// Whether the command can cut power to a connected device.
    public var affectsPortPower: Bool {
        switch self {
        case .portOutput, .portTimer: return true
        default: return false
        }
    }
}

/// What a link reports to its owner.
public enum LinkEvent: Sendable {
    case phase(ConnectionPhase)
    case discovered(DiscoveredCharger)
    case connected(id: UUID, name: String?)
    case deviceInfo(DeviceInfo)
    case telemetry(ChargerTelemetry)
    case warning(LinkWarning?)
    case log(String)
}

public enum LinkWarning: Equatable, Sendable {
    /// The charger did not accept the account identity: reads may still work,
    /// controls will likely be refused.
    case identityRejected
    case stageSkipped(HandshakeStage)
}

/// Anything that can stand in for a charger: the real Bluetooth link or the simulator.
@MainActor
public protocol ChargerLink: AnyObject {
    var onEvent: (@MainActor (LinkEvent) -> Void)? { get set }
    func start()
    func startScanning()
    func stopScanning()
    func connect(to id: UUID)
    func disconnect()
    func perform(_ command: ChargerCommand) async throws

    /// Pushes a 240×240 JPEG to the charger's screen as a custom screensaver.
    /// Pixels that land cannot be deleted again; callers must have the user's
    /// acknowledgement before calling this.
    func pushCover(
        jpeg: [UInt8], reference: CoverImageReference,
        onProgress: @escaping @Sendable (CoverTransferProgress) -> Void
    ) async throws -> CoverTransferOutcome
    func cancelCoverPush()
    /// Re-selects a cover the charger already holds.
    func selectCover(_ reference: CoverImageReference) async throws -> UInt16?
    /// The picture id the charger reports it is showing, if any.
    func readCoverPictureID() async throws -> UInt16?
}

/// One point on the live power chart.
public struct PowerSample: Identifiable, Equatable, Sendable {
    public var id: Date { date }
    public var date: Date
    public var ports: [Double]
    public var total: Double { ports.reduce(0, +) }

    public init(date: Date, ports: [Double]) {
        self.date = date
        self.ports = ports
    }
}

extension HandshakeStage {
    /// Fraction of the handshake ladder completed, for progress UI.
    public var progress: Double {
        Double(rawValue) / Double(HandshakeStage.sessionReady.rawValue)
    }
}
