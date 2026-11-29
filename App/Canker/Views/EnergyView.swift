import Charts
import ChargerKit
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

struct EnergyView: View {
    @Environment(ChargerStore.self) private var store
    @AppStorage("energyRangeDays") private var rangeDays = 7
    @AppStorage("pricePerKWh") private var pricePerKWh = 0.0
    @State private var confirmingReset = false

    private var currency: String { Locale.current.currency?.identifier ?? "USD" }

    var body: some View {
        let days = store.ledger.recentDays(rangeDays)
        let periodTotal = days.reduce(0) { $0 + $1.total }
        let today = store.ledger.today()

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Range", selection: $rangeDays) {
                        Text("7 Days").tag(7)
                        Text("30 Days").tag(30)
                    }
                    .pickerStyle(.segmented)

                    GlassEffectContainer(spacing: 12) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                            SummaryTile(title: "Today", value: Format.energy(today.total), cost: cost(today.total))
                            SummaryTile(
                                title: rangeDays == 7 ? "Last 7 Days" : "Last 30 Days",
                                value: Format.energy(periodTotal), cost: cost(periodTotal)
                            )
                            SummaryTile(
                                title: "Lifetime", value: Format.energy(store.ledger.lifetimeWattHours),
                                cost: cost(store.ledger.lifetimeWattHours)
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Energy by Day")
                            .font(.headline)
                        Chart {
                            ForEach(days) { day in
                                ForEach(A2687Port.allCases, id: \.self) { port in
                                    BarMark(
                                        x: .value("Day", day.date ?? .now, unit: .day),
                                        y: .value("Energy", day.wattHours[port.rawValue])
                                    )
                                    .foregroundStyle(by: .value("Port", port.label))
                                    .cornerRadius(3)
                                }
                            }
                        }
                        .chartForegroundStyleScale([
                            "C1": A2687Port.c1.tint.gradient,
                            "C2": A2687Port.c2.tint.gradient,
                            "C3": A2687Port.c3.tint.gradient,
                        ])
                        .chartYAxis {
                            AxisMarks(position: .leading) { value in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let wh = value.as(Double.self) { Text(verbatim: Format.energy(wh)) }
                                }
                            }
                        }
                        .frame(height: 240)
                        if periodTotal == 0 {
                            Text("Energy is recorded while Canker is connected to your charger. Demo data is never recorded.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(20)
                    .glassEffect(.regular, in: .rect(cornerRadius: 28))

                    VStack(alignment: .leading, spacing: 8) {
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
                    }
                    .padding(20)
                    .glassEffect(.regular, in: .rect(cornerRadius: 28))
                }
                .padding()
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { AmbientBackground(power: store.totalPower) }
            .navigationTitle("Energy")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(
                        item: EnergyCSV(ledger: store.ledger),
                        preview: SharePreview("Canker Energy.csv", image: Image(systemName: "tablecells"))
                    ) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset History", systemImage: "trash", role: .destructive) {
                        confirmingReset = true
                    }
                    .confirmationDialog("Erase all energy history?", isPresented: $confirmingReset, titleVisibility: .visible) {
                        Button("Erase History", role: .destructive) { store.resetEnergyHistory() }
                    }
                }
            }
        }
    }

    private func cost(_ wattHours: Double) -> String? {
        guard pricePerKWh > 0 else { return nil }
        return (wattHours / 1000 * pricePerKWh).formatted(.currency(code: currency))
    }
}

private struct SummaryTile: View {
    let title: LocalizedStringKey
    let value: String
    let cost: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
            if let cost {
                Text(verbatim: cost)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

/// Daily energy as CSV, for the share sheet.
struct EnergyCSV: Transferable {
    let ledger: EnergyLedger

    var text: String {
        var lines = ["date,c1_wh,c2_wh,c3_wh,total_wh"]
        for key in ledger.days.keys.sorted() {
            let wh = ledger.days[key] ?? [0, 0, 0]
            let fields = (wh + [wh.reduce(0, +)]).map { String(format: "%.3f", $0) }
            lines.append(([key] + fields).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { csv in
            Data(csv.text.utf8)
        }
        .suggestedFileName("Canker Energy.csv")
    }
}
