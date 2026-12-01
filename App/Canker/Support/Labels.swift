import ChargerKit
import SwiftUI

// User-facing names for protocol values. Kept in the app so the protocol
// package stays free of UI strings.

extension Color {
    /// The one accent colour: anything that is delivering power is yellow.
    /// Use for fills; text on it should be black.
    static let charge = Color.yellow
    /// Yellow for text and glyphs: amber in light mode so it stays legible on white.
    static let chargeText = Color.accentColor
    /// The blue of the USB-C tongues on the real charger (from the official model).
    static let port = Color(red: 0.27, green: 0.64, blue: 0.84)
}

/// A USB-C receptacle seen head-on: the rounded opening and its tongue.
struct USBCPortIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let line = max(1.2, size.height * 0.16)
            ZStack {
                Capsule()
                    .strokeBorder(lineWidth: line)
                Capsule()
                    .frame(width: size.width * 0.58, height: max(1.5, size.height * 0.24))
            }
        }
        .aspectRatio(2.6, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

extension A2687.Port {
    /// Shades of the charge colour, so stacked charts can tell ports apart
    /// without introducing more hues.
    var shade: Color {
        switch self {
        case .c1: .charge
        case .c2: .charge.opacity(0.62)
        case .c3: .charge.opacity(0.32)
        }
    }

    static var chartScale: KeyValuePairs<String, Color> {
        ["C1": A2687.Port.c1.shade, "C2": A2687.Port.c2.shade, "C3": A2687.Port.c3.shade]
    }
}

extension ChargingMode {
    static let selectable: [ChargingMode] = [.ai, .standard, .custom]

    var title: LocalizedStringKey {
        switch self {
        case .ai: "AI Mode"
        case .standard: "Standard"
        case .custom: "Custom"
        case .unknown: "Unknown"
        }
    }

    var symbol: String {
        switch self {
        case .ai: "sparkles"
        case .standard: "bolt"
        case .custom: "slider.horizontal.3"
        case .unknown: "questionmark"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .ai: "The charger shares 160 W between ports on its own, based on what each device asks for."
        case .standard: "Fixed allocation rules. Choose which port gets priority below."
        case .custom: "Set a power limit for each port yourself."
        case .unknown: ""
        }
    }
}

extension FixedAllocation {
    var title: LocalizedStringKey {
        switch self {
        case .c1Priority: "C1 Max Power First"
        case .dualLaptop: "Dual Laptop"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .c1Priority: "C1 keeps up to 140 W; the other ports share what is left."
        case .dualLaptop: "C1 and C2 split power evenly for two laptops."
        }
    }
}

extension DeviceLanguage {
    var title: LocalizedStringKey {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "Simplified Chinese"
        case .japanese: "Japanese"
        case .german: "German"
        }
    }
}

extension ScreenTimeout {
    var title: LocalizedStringKey {
        switch self {
        case .thirtySeconds: "30 Seconds"
        case .oneMinute: "1 Minute"
        case .fiveMinutes: "5 Minutes"
        case .thirtyMinutes: "30 Minutes"
        case .twelveHours: "12 Hours"
        }
    }
}

extension ScreenOrientation {
    var title: LocalizedStringKey {
        switch self {
        case .up: "Up"
        case .left: "Left"
        case .down: "Down"
        case .right: "Right"
        }
    }

    var symbol: String {
        switch self {
        case .up: "arrow.up"
        case .left: "arrow.left"
        case .down: "arrow.down"
        case .right: "arrow.right"
        }
    }
}

extension CableCapability {
    var title: LocalizedStringKey? {
        switch self {
        case .max60W: "60 W Cable"
        case .max100W: "100 W Cable"
        case .epr240W: "240 W EPR Cable"
        case .none: nil
        case .unknown: "Unknown Cable"
        }
    }
}

extension ConnectionPhase {
    var title: LocalizedStringKey {
        switch self {
        case .idle: "Not Connected"
        case .bluetoothUnavailable(.poweredOff): "Bluetooth Is Off"
        case .bluetoothUnavailable(.unauthorized): "Bluetooth Not Allowed"
        case .bluetoothUnavailable(.unsupported): "Bluetooth Unsupported"
        case .bluetoothUnavailable(.resetting): "Bluetooth Restarting"
        case .scanning: "Searching…"
        case .connecting: "Connecting…"
        case .negotiating: "Securing Connection…"
        case .ready: "Connected"
        case .failed: "Connection Lost"
        }
    }

    var symbol: String {
        switch self {
        case .ready: "bolt.horizontal.circle.fill"
        case .scanning, .connecting, .negotiating: "antenna.radiowaves.left.and.right"
        case .bluetoothUnavailable: "exclamationmark.triangle.fill"
        case .failed: "bolt.horizontal.circle"
        case .idle: "powerplug"
        }
    }

    var tint: Color {
        switch self {
        case .ready: .charge
        case .bluetoothUnavailable, .failed: .orange
        case .scanning, .connecting, .negotiating, .idle: .secondary
        }
    }
}

extension LinkFailure {
    var message: LocalizedStringKey {
        switch self {
        case .notACharger: "This device is not a supported charger."
        case .missingCharacteristics: "The charger did not offer the expected Bluetooth services."
        case .stageTimedOut: "The charger stopped answering while connecting. Move closer, and make sure the Anker app is fully closed."
        case .deviceRejected: "The charger refused the connection."
        case .handshakeFailed: "The secure connection could not be set up."
        case .silentSession(true): "The charger rejected this account and sends no data. Sign in with the Anker account the charger is bound to."
        case .silentSession(false): "Connected, but the charger sends no data. Sign in with the Anker account it is bound to."
        case .disconnected: "The Bluetooth connection dropped. Reconnecting automatically…"
        }
    }
}

extension CommandError {
    var message: LocalizedStringKey {
        switch self {
        case .notReady: "The charger is not connected."
        case .portControlDisabled: "Turn on Allow Port Control in Settings first."
        case .valueTooLong: "The command is too long for this Bluetooth connection."
        case .writeFailed: "The command could not be sent."
        case .timedOut: "The charger did not answer in time."
        case .rejected: "The charger refused this change."
        case .invalidValue: "That value is out of range."
        }
    }
}

extension AnkerLoginError {
    var message: LocalizedStringKey {
        switch self {
        case .invalidEmail: "Check the email address."
        case .emptyPassword: "Enter your password."
        case .invalidPhoneNumber: "Enter an 11-digit mainland China phone number."
        case .invalidVerificationCode: "Enter the 6-digit code from the text message."
        case .phoneLoginRequired: "Mainland China accounts sign in with a phone number and code."
        case .network(let detail): "Network error: \(detail)"
        case .server(let code, let message): "Sign-in failed: \(message) (\(code))"
        case .malformedResponse: "The server sent a reply that could not be read."
        case .missingUserID: "Signed in, but the server returned no account ID."
        }
    }
}

/// Shows any error as a localized message.
struct ErrorText: View {
    let error: Error

    var body: some View {
        switch error {
        case let error as CommandError: Text(error.message)
        case let error as AnkerLoginError: Text(error.message)
        case let error as LinkFailure: Text(error.message)
        default: Text(error.localizedDescription)
        }
    }
}

enum Format {
    static func watts(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    static func energy(_ wattHours: Double) -> String {
        if wattHours >= 1000 {
            return (wattHours / 1000).formatted(.number.precision(.fractionLength(2))) + " kWh"
        }
        return wattHours.formatted(.number.precision(.fractionLength(wattHours < 10 ? 2 : 1))) + " Wh"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let value = Int(max(0, seconds).rounded())
        if value < 60 { return "\(value) s" }
        return Duration.seconds(value).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    static func duration(_ seconds: UInt32) -> String {
        Duration.seconds(Int(seconds)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// Names for what is plugged into a port, from the USB-PD Discover Identity
/// the charger reports (vendor id + product id).
enum USBVendors {
    static let names: [UInt16: String] = [
        0x05AC: "Apple", 0x04E8: "Samsung", 0x18D1: "Google", 0x12D1: "Huawei", 0x2717: "Xiaomi",
        0x22D9: "OPPO", 0x2A70: "OnePlus", 0x2D95: "vivo", 0x17EF: "Lenovo", 0x413C: "Dell",
        0x03F0: "HP", 0x045E: "Microsoft", 0x0B05: "ASUS", 0x1532: "Razer", 0x054C: "Sony",
        0x057E: "Nintendo", 0x291A: "Anker", 0x0BDA: "Realtek", 0x8087: "Intel", 0x1D6B: "Linux",
        0x046D: "Logitech", 0x0FCE: "Sony Ericsson", 0x1949: "Amazon", 0x2B0E: "Meizu", 0x2A45: "Meizu",
    ]

    /// Device classes Apple reports in its PD identity. Apple uses one id per
    /// class, not per model, so these name the kind of device only. Each entry
    /// is backed by a published PD capture (hackaday.io, "A Mac and an iPad
    /// walk into a bar", parts 2–3): the Mac answers 0x7308 / "Macintosh",
    /// the iPad 0x7109 / "iPad".
    static let appleProducts: [UInt16: LocalizedStringResource] = [
        0x7308: "Mac",
        0x7109: "iPad",
    ]

    /// The vendor and, where known, the kind of device.
    static func kind(_ device: USBDeviceID) -> String? {
        if device.vendorID == 0x05AC, let product = appleProducts[device.productID] {
            return "Apple " + String(localized: product)
        }
        return names[device.vendorID]
    }

    static func describe(_ device: USBDeviceID, customName: String? = nil) -> String {
        if let customName, !customName.isEmpty { return "\(customName) · \(device.hexDescription)" }
        if let kind = kind(device) { return "\(kind) · \(device.hexDescription)" }
        return "USB \(device.hexDescription)"
    }
}

/// Names the user gave to devices by their USB identity, e.g. "iPhone 17 Pro"
/// for 05AC:7517. Kept on this device only.
@MainActor
@Observable
final class DeviceNameBook {
    private(set) var names: [String: String]
    private static let key = "deviceNames"

    init() {
        names = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    func name(for device: USBDeviceID) -> String? { names[device.hexDescription] }

    /// Adds names from another device; names set here win.
    func merge(_ remote: [String: String]) {
        let merged = remote.merging(names) { _, local in local }
        guard merged != names else { return }
        names = merged
        UserDefaults.standard.set(names, forKey: Self.key)
    }

    func setName(_ name: String, for device: USBDeviceID) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        names[device.hexDescription] = trimmed.isEmpty ? nil : trimmed
        UserDefaults.standard.set(names, forKey: Self.key)
    }
}
