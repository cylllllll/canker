import A2687Protocol
import Foundation

/// Energy delivered per port, per local calendar day, integrated from live power.
public struct EnergyLedger: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable, Identifiable {
        public var id: String { key }
        /// `yyyy-MM-dd` in the local calendar.
        public var key: String
        /// Watt-hours for C1, C2, C3.
        public var wattHours: [Double]
        public var total: Double { wattHours.reduce(0, +) }

        public var date: Date? { EnergyLedger.keyFormatter.date(from: key) }
    }

    public private(set) var days: [String: [Double]] = [:]
    private var lastSampleAt: Date?

    /// Gaps longer than this are treated as an outage, not as constant draw.
    public static let maxGap: TimeInterval = 30

    public init() {}

    static let keyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    public mutating func record(_ telemetry: ChargerTelemetry) {
        defer { lastSampleAt = telemetry.receivedAt }
        guard let last = lastSampleAt else { return }
        let dt = telemetry.receivedAt.timeIntervalSince(last)
        guard dt > 0, dt <= Self.maxGap else { return }
        let key = Self.keyFormatter.string(from: telemetry.receivedAt)
        var bucket = days[key] ?? [0, 0, 0]
        for port in telemetry.ports where port.isOn {
            bucket[port.port.rawValue] += port.power * dt / 3600
        }
        days[key] = bucket
    }

    /// Ends the current integration run, e.g. after a disconnect.
    public mutating func breakRun() { lastSampleAt = nil }

    public mutating func reset() {
        days.removeAll()
        lastSampleAt = nil
    }

    /// The most recent `count` days, oldest first, with empty days filled in.
    public func recentDays(_ count: Int, endingAt end: Date = Date(), calendar: Calendar = .current) -> [Day] {
        (0..<count).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: end) else { return nil }
            let key = Self.keyFormatter.string(from: date)
            return Day(key: key, wattHours: days[key] ?? [0, 0, 0])
        }
    }

    public var lifetimeWattHours: Double { days.values.reduce(0) { $0 + $1.reduce(0, +) } }

    public func today(_ now: Date = Date()) -> Day {
        let key = Self.keyFormatter.string(from: now)
        return Day(key: key, wattHours: days[key] ?? [0, 0, 0])
    }

    private enum CodingKeys: String, CodingKey { case days }
}
