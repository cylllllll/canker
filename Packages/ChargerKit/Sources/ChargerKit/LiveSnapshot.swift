import A2687Protocol
import Foundation

/// The live state of a charger, in a form that can travel through iCloud so
/// devices that are not connected can show it.
public struct LiveSnapshot: Codable, Equatable, Sendable {
    public struct Port: Codable, Equatable, Sendable {
        public var index: Int
        public var statusCode: UInt8
        public var voltage: Double
        public var current: Double
        public var power: Double
        public var control: [UInt8]?
        public var vendorID: UInt16?
        public var productID: UInt16?
    }

    public struct Settings: Codable, Equatable, Sendable {
        public var screenTimeout: UInt8?
        public var screenBrightness: UInt8?
        public var chargingMode: UInt8?
        public var screenOrientation: UInt8?
        public var gyroscopeEnabled: Bool?
    }

    public var receivedAt: Date
    public var ports: [Port]
    public var settings: Settings?
    /// The charger's display name on the device that is connected.
    public var chargerName: String
    public var firmwareVersion: String?

    public init(telemetry: ChargerTelemetry, chargerName: String, firmwareVersion: String?) {
        receivedAt = telemetry.receivedAt
        ports = telemetry.ports.map { port in
            Port(
                index: port.port.rawValue, statusCode: port.statusCode,
                voltage: port.voltage, current: port.current, power: port.power,
                control: port.control.map(Self.encode),
                vendorID: port.connectedDevice?.vendorID, productID: port.connectedDevice?.productID
            )
        }
        settings = telemetry.settings.map {
            Settings(
                screenTimeout: $0.screenTimeout, screenBrightness: $0.screenBrightness,
                chargingMode: $0.chargingMode, screenOrientation: $0.screenOrientation,
                gyroscopeEnabled: $0.gyroscopeEnabled
            )
        }
        self.chargerName = chargerName
        self.firmwareVersion = firmwareVersion
    }

    /// Rebuilds telemetry the interface can show.
    public var telemetry: ChargerTelemetry {
        let ports = ports.compactMap { port -> PortTelemetry? in
            guard let id = A2687.Port(rawValue: port.index) else { return nil }
            let control = port.control.flatMap(PortControl.init(bytes:))
            var telemetry = PortTelemetry(
                port: id, statusCode: port.statusCode,
                voltage: port.voltage, current: port.current, power: port.power,
                cable: control?.cable, control: control,
                connectedDevice: port.vendorID.flatMap { vendor in
                    port.productID.map { USBDeviceID(vendorID: vendor, productID: $0) }
                }
            )
            telemetry.chargingProfile = telemetry.isDelivering ? control?.chargingProfile : nil
            return telemetry
        }
        let settings = self.settings.map {
            DeviceSettings(
                screenTimeout: $0.screenTimeout, screenBrightness: $0.screenBrightness,
                chargingMode: $0.chargingMode, screenOrientation: $0.screenOrientation,
                gyroscopeEnabled: $0.gyroscopeEnabled
            )
        }
        return ChargerTelemetry(
            ports: ports, receivedAt: receivedAt,
            sourceOpcode: A2687.Opcode.realtimeReport, settings: settings
        )
    }

    /// The 12-byte control block, as the charger sends it.
    private static func encode(_ control: PortControl) -> [UInt8] {
        func u32(_ value: UInt32) -> [UInt8] {
            [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
        }
        return [control.switchStatus, control.countdownTaskStatus]
            + u32(control.countdownTotal) + u32(control.countdownRemaining)
            + [control.cableCode, control.profileCode] + control.extraBytes
    }
}

/// Live data received from another device through iCloud.
public struct RemoteLiveSource: Equatable, Sendable {
    /// The device that is connected to the charger, e.g. "iPad".
    public var deviceName: String
    public var chargerName: String
    public var updatedAt: Date

    public init(deviceName: String, chargerName: String, updatedAt: Date) {
        self.deviceName = deviceName
        self.chargerName = chargerName
        self.updatedAt = updatedAt
    }
}
