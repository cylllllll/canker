import Charts
import ChargerKit
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Energy history, following Charker's analysis: a summary for the chosen
/// range, a trend chart, the share by port, the load distribution and the
/// list of connection sessions.
struct EnergyView: View {
    @Environment(ChargerStore.self) private var store
    @AppStorage("energyRange") private var range: EnergyRange = .day
    @AppStorage("energyMetric") private var metric: EnergyMetric = .energy
    @AppStorage("pricePerKWh") private var pricePerKWh = 0.0
    @State private var clearing: ClearScope?
    @State private var selectedDate: Date?

    private var currency: String { Locale.current.currency?.identifier ?? "USD" }

    var body: some View {
        let now = Date()
        let calendar = Calendar.current
        let start = range.start(now: now, calendar: calendar)
        // "This session" is this device's own run; every other range includes
        // what other devices recorded and shared through iCloud.
        let energy = store.displayEnergy
        let summary = range == .session ? store.energy.currentSessionSummary : energy.summary(from: start, to: now)
        let periods = range == .session
            ? (store.energy.currentSessionPeriod.map { [$0] } ?? [])
            : energy.periods(from: start, to: now, granularity: range.granularity, calendar: calendar)
        let sessions = range == .session ? store.energy.sessionRecords(from: start, to: now) : energy.sessionRecords(from: start, to: now)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Range", selection: $range) {
                        ForEach(EnergyRange.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    SummaryCard(summary: summary, range: range, cost: cost(summary.energyWh)) {
                        store.endEnergySession()
                    }

                    TrendCard(periods: periods, range: range, metric: $metric, selectedDate: $selectedDate)

                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            PortShareCard(summary: summary)
                            LoadProfileCard(periods: periods)
                        }
                        VStack(spacing: 16) {
                            PortShareCard(summary: summary)
                            LoadProfileCard(periods: periods)
                        }
                    }

                    SessionList(sessions: Array(sessions.prefix(50)), cost: cost)

                    PriceCard(pricePerKWh: $pricePerKWh, currency: currency)

                    if let warning = store.energyWarning ?? store.energy.skippedCompactionNotice {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text(store.remoteEnergy.isEmpty
                         ? "Energy is estimated on this device from the charger’s live readings while Canker is connected. Time when Canker is not connected is not counted. Demo data is never recorded."
                         : "Includes energy recorded by your other devices through iCloud. Clearing history only clears what this device recorded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Energy")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ShareLink(item: EnergyExport(text: store.energyCSV(), format: .csv),
                                  preview: SharePreview("Canker Energy.csv", image: Image(systemName: "tablecells"))) {
                            Label("Export CSV", systemImage: "tablecells")
                        }
                        ShareLink(item: EnergyExport(text: String(decoding: store.energyJSON(), as: UTF8.self), format: .json),
                                  preview: SharePreview("Canker Energy.json", image: Image(systemName: "curlybraces"))) {
                            Label("Export JSON", systemImage: "curlybraces")
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(ClearScope.allCases) { scope in
                            Button(scope.menuTitle, role: .destructive) { clearing = scope }
                        }
                    } label: {
                        Label("Clear History", systemImage: "trash")
                    }
                }
            }
            .confirmationDialog(
                clearing?.confirmTitle ?? "",
                isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }),
                titleVisibility: .visible,
                presenting: clearing
            ) { scope in
                Button(scope.confirmButton, role: .destructive) {
                    store.clearEnergy(in: scope.interval(now: Date(), calendar: .current))
                }
            } message: { _ in
                Text("This cannot be undone.")
            }
        }
    }

    private func cost(_ wattHours: Double) -> String? {
        guard pricePerKWh > 0 else { return nil }
        return (wattHours / 1000 * pricePerKWh).formatted(.currency(code: currency))
    }
}

// MARK: - Ranges and metrics

enum EnergyRange: String, CaseIterable, Identifiable {
    case session, day, week, month, all

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .session: "Session"
        case .day: "Today"
        case .week: "Week"
        case .month: "Month"
        case .all: "All"
        }
    }

    var summaryTitle: LocalizedStringKey {
        switch self {
        case .session: "This Session"
        case .day: "Today"
        case .week: "This Week"
        case .month: "This Month"
        case .all: "All Time"
        }
    }

    var granularity: EnergyHistoryGranularity {
        switch self {
        case .session, .day: .hour
        case .week, .month: .day
        case .all: .month
        }
    }

    func start(now: Date, calendar: Calendar) -> Date? {
        switch self {
        case .session, .all: nil
        case .day: calendar.startOfDay(for: now)
        case .week: calendar.dateInterval(of: .weekOfYear, for: now)?.start
        case .month: calendar.dateInterval(of: .month, for: now)?.start
        }
    }
}

enum EnergyMetric: String, CaseIterable, Identifiable {
    case energy, average, peak

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .energy: "Energy"
        case .average: "Average"
        case .peak: "Peak"
        }
    }

    func value(_ period: EnergyPeriodRecord) -> Double {
        let value: Double
        switch self {
        case .energy: value = period.energyWh
        case .average: value = period.averageWatts
        case .peak: value = period.peakWatts
        }
        return value.isFinite ? max(0, value) : 0
    }

    func label(_ value: Double) -> String {
        switch self {
        case .energy: Format.energy(value)
        case .average, .peak: "\(Int(value.rounded())) W"
        }
    }
}

enum ClearScope: String, CaseIterable, Identifiable {
    case day, week, month, all

    var id: String { rawValue }

    var menuTitle: LocalizedStringKey {
        switch self {
        case .day: "Clear Today…"
        case .week: "Clear This Week…"
        case .month: "Clear This Month…"
        case .all: "Clear All History…"
        }
    }

    var confirmTitle: LocalizedStringKey {
        switch self {
        case .day: "Clear today’s energy records?"
        case .week: "Clear this week’s energy records?"
        case .month: "Clear this month’s energy records?"
        case .all: "Clear all energy records?"
        }
    }

    var confirmButton: LocalizedStringKey {
        switch self {
        case .day: "Clear Today"
        case .week: "Clear This Week"
        case .month: "Clear This Month"
        case .all: "Clear All History"
        }
    }

    func interval(now: Date, calendar: Calendar) -> DateInterval? {
        switch self {
        case .day: calendar.dateInterval(of: .day, for: now)
        case .week: calendar.dateInterval(of: .weekOfYear, for: now)
        case .month: calendar.dateInterval(of: .month, for: now)
        case .all: nil
        }
    }
}

// MARK: - Cards

private struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }
}

private struct SummaryCard: View {
    let summary: EnergyHistorySummary
    let range: EnergyRange
    let cost: String?
    let endSession: () -> Void

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(range.summaryTitle)
                    .font(.headline)
                Spacer()
                if range == .session {
                    Button("End Session", action: endSession)
                        .font(.subheadline)
                        .buttonStyle(.glass)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: Format.energy(summary.energyWh))
                    .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                if let cost {
                    Text(verbatim: "≈ \(cost)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 6) {
                GridRow {
                    metric("Active", Format.duration(summary.activeSeconds))
                    metric("Average", "\(Int(summary.averageWatts.rounded())) W")
                }
                GridRow {
                    metric("Peak", "\(Int(summary.peakWatts.rounded())) W")
                    metric("Sessions", "\(summary.sessionCount)")
                }
            }
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.callout.weight(.medium).monospacedDigit())
        }
    }
}

private struct TrendCard: View {
    let periods: [EnergyPeriodRecord]
    let range: EnergyRange
    @Binding var metric: EnergyMetric
    @Binding var selectedDate: Date?

    var body: some View {
        Card {
            HStack {
                Text("Trend")
                    .font(.headline)
                Spacer()
                Picker("Metric", selection: $metric) {
                    ForEach(EnergyMetric.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
            let selected = selectedDate.flatMap { date in
                periods.min { abs($0.startedAt.timeIntervalSince(date)) < abs($1.startedAt.timeIntervalSince(date)) }
            }
            if periods.isEmpty {
                Text("No records in this range yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Chart(periods) { period in
                    BarMark(
                        x: .value("Time", period.startedAt, unit: unit),
                        y: .value("Value", metric.value(period))
                    )
                    .foregroundStyle(selected == nil || selected?.startedAt == period.startedAt ? Color.charge : Color.charge.opacity(0.35))
                    .cornerRadius(3)
                }
                .chartXSelection(value: $selectedDate)
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let number = value.as(Double.self) { Text(verbatim: metric.label(number)) }
                        }
                    }
                }
                .frame(height: 200)
                Group {
                    if let selected {
                        Text(verbatim: "\(selected.startedAt.formatted(dateFormat)) · \(metric.label(metric.value(selected)))")
                    } else {
                        Text("Touch the chart to inspect a bar.")
                    }
                }
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private var unit: Calendar.Component {
        switch range.granularity {
        case .hour: .hour
        case .day: .day
        case .month: .month
        }
    }

    private var dateFormat: Date.FormatStyle {
        switch range.granularity {
        case .hour: .dateTime.month().day().hour()
        case .day: .dateTime.month().day()
        case .month: .dateTime.year().month()
        }
    }
}

private struct PortShareCard: View {
    let summary: EnergyHistorySummary

    var body: some View {
        let values = A2687Port.allCases.map { port in
            summary.perPortWh.indices.contains(port.rawValue) ? max(0, summary.perPortWh[port.rawValue]) : 0
        }
        let total = values.reduce(0, +)
        Card {
            Text("Share by Port")
                .font(.headline)
            HStack(spacing: 18) {
                Chart(A2687Port.allCases, id: \.self) { port in
                    SectorMark(angle: .value("Energy", total > 0 ? values[port.rawValue] : 1), innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(total > 0 ? port.shade : Color(.tertiarySystemFill))
                        .cornerRadius(3)
                }
                .frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(A2687Port.allCases, id: \.self) { port in
                        HStack(spacing: 8) {
                            Circle().fill(port.shade).frame(width: 8, height: 8)
                            Text(verbatim: port.label).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(verbatim: total > 0 ? "\(Int((values[port.rawValue] / total * 100).rounded()))%" : "—")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

/// Time spent in each power band, as in Charker's load distribution.
private struct LoadProfileCard: View {
    let periods: [EnergyPeriodRecord]

    var body: some View {
        let bands = Self.bands(periods)
        let ceiling = max(bands.map(\.seconds).max() ?? 0, 1)
        Card {
            Text("Load Profile")
                .font(.headline)
            VStack(spacing: 10) {
                ForEach(bands, id: \.label) { band in
                    HStack(spacing: 10) {
                        Text(verbatim: band.label)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 76, alignment: .leading)
                        GeometryReader { proxy in
                            Capsule()
                                .fill(Color(.tertiarySystemFill))
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.charge.opacity(band.opacity))
                                        .frame(width: proxy.size.width * band.seconds / ceiling)
                                }
                        }
                        .frame(height: 10)
                        Text(verbatim: Format.duration(band.seconds))
                            .font(.caption.monospacedDigit())
                            .frame(width: 56, alignment: .trailing)
                    }
                }
            }
        }
    }

    struct Band { let label: String; let seconds: TimeInterval; let opacity: Double }

    static func bands(_ periods: [EnergyPeriodRecord]) -> [Band] {
        let edges: [Double] = [0, 20, 60, 100, .greatestFiniteMagnitude]
        let labels = ["0–20 W", "20–60 W", "60–100 W", "100–160 W"]
        let opacities = [0.34, 0.52, 0.72, 1.0]
        return (0..<4).map { index in
            let seconds = periods.reduce(0) { total, period in
                (edges[index]..<edges[index + 1]).contains(period.averageWatts) ? total + period.activeSeconds : total
            }
            return Band(label: labels[index], seconds: seconds, opacity: opacities[index])
        }
    }
}

/// Each continuous connection, newest first.
private struct SessionList: View {
    let sessions: [EnergySessionRecord]
    let cost: (Double) -> String?

    var body: some View {
        Card {
            HStack {
                Text("Sessions")
                    .font(.headline)
                Spacer()
                Text(verbatim: "\(sessions.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if sessions.isEmpty {
                Text("Each continuous connection to the charger appears here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(sessions) { session in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.startedAt, format: .dateTime.month().day().hour().minute())
                                    .font(.subheadline.weight(.medium))
                                Text(verbatim: "\(Format.duration(session.activeSeconds)) · \(Int(session.averageWatts.rounded())) W · \(Int(session.peakWatts.rounded())) W max")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(verbatim: Format.energy(session.energyWh))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                if let cost = cost(session.energyWh) {
                                    Text(verbatim: cost).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 8)
                        if session.id != sessions.last?.id { Divider() }
                    }
                }
            }
        }
    }
}

private struct PriceCard: View {
    @Binding var pricePerKWh: Double
    let currency: String

    var body: some View {
        Card {
            Text("Electricity Price")
                .font(.headline)
            HStack {
                Text("Per kWh")
                Spacer()
                TextField("Price", value: $pricePerKWh, format: .currency(code: currency))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 140)
            }
            Text("Enter 0 to hide cost estimates.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Energy history as a file for the share sheet.
struct EnergyExport: Transferable {
    enum Format { case csv, json }
    let text: String
    let format: Format

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { export in Data(export.text.utf8) }
            .exportingCondition { $0.format == .csv }
            .suggestedFileName("Canker Energy.csv")
        DataRepresentation(exportedContentType: .json) { export in Data(export.text.utf8) }
            .exportingCondition { $0.format == .json }
            .suggestedFileName("Canker Energy.json")
    }
}
