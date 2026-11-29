import Foundation

/// A charger the user has connected to before.
public struct SavedCharger: Codable, Equatable, Identifiable, Sendable {
    /// CoreBluetooth's per-device identifier, the key reconnects use.
    public var id: UUID
    /// The user's name for it ("Desk", "Bedroom"). Empty means unnamed.
    public var nickname: String
    /// The name the charger advertises over Bluetooth.
    public var advertisedName: String?
    /// From the handshake. Lets a charger whose Bluetooth identifier changed
    /// rejoin its old entry instead of appearing twice.
    public var serialNumber: String?
    public var firmwareVersion: String?
    public var lastConnectedAt: Date?

    public static let nicknameLimit = 24

    public init(
        id: UUID, nickname: String = "", advertisedName: String? = nil,
        serialNumber: String? = nil, firmwareVersion: String? = nil, lastConnectedAt: Date? = nil
    ) {
        self.id = id
        self.nickname = Self.normalized(nickname)
        self.advertisedName = advertisedName
        self.serialNumber = serialNumber
        self.firmwareVersion = firmwareVersion
        self.lastConnectedAt = lastConnectedAt
    }

    /// What to call it in the interface. The advertised Bluetooth name embeds
    /// the serial number, so it is not used as a title.
    public var displayName: String {
        nickname.isEmpty ? "Anker Prime 160W" : nickname
    }

    public static func normalized(_ nickname: String) -> String {
        String(nickname.trimmingCharacters(in: .whitespacesAndNewlines).prefix(nicknameLimit))
    }
}
