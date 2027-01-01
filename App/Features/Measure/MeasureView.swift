import Charts
import GymCore
import SwiftData
import SwiftUI

/// Body measurements list, pushed from Profile (it lives inside Profile's NavigationStack).
struct MeasureView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyMeasurement.date, order: .reverse) private var entries: [BodyMeasurement]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        List {
            ForEach(MeasurementKind.allCases.filter { $0 != .height }, id: \.self) { kind in // height: Profile's body card
                NavigationLink(value: kind) { row(kind) }
                    .listRowInsets(EdgeInsets(top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Theme.cardBorder)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Body Measurements")
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large) // a large title is cut off
        .task {
            #if DEBUG
            MeasureDebug.seedIfRequested(context: context)
            #endif
        }
    }

    private func row(_ kind: MeasurementKind) -> some View {
        let latest = entries.first { $0.kindRaw == kind.rawValue }
        return AdaptiveRow {
            Text(kind.displayName).rowTitle()
        } value: {
            if let latest {
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                    Text(MeasureFormat.value(latest.value, kind)).appFont(17, mono: true)
                    Text(latest.date.formatted(.dateTime.month(.abbreviated).day().year())).captionText()
                }
            } else {
                Text("No entries").rowSub()
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: Metric.rowHeight)
    }
}

enum MeasureFormat {
    /// 182.4 -> "182.4 lb", 15 -> "15%", 32.5 -> "32.5 in" (or kg / cm, as chosen in Settings).
    static func value(_ v: Double, _ kind: MeasurementKind) -> String {
        let unit = unit(kind), number = Fmt.weight(shown(v, kind))
        return unit == "%" ? "\(number)%" : "\(number) \(unit)"
    }
    /// A stored value (lb, %, in) in the chosen units.
    static func shown(_ v: Double, _ kind: MeasurementKind) -> Double { kind.display(v, .current, .current) }
    static func unit(_ kind: MeasurementKind) -> String { kind.unit(.current, .current) }
}

struct MeasureDetailView: View {
    let kind: MeasurementKind
    @Environment(\.modelContext) private var context
    @Query private var entries: [BodyMeasurement]
    @State private var editing: EditTarget?
    @State private var pendingDelete: BodyMeasurement?

    enum EditTarget: Identifiable {
        case new, existing(BodyMeasurement)
        var id: String {
            switch self {
            case .new: "new"
            case .existing(let m): "\(m.persistentModelID.hashValue)"
            }
        }
    }

    init(kind: MeasurementKind) {
        self.kind = kind
        let raw = kind.rawValue
        _entries = Query(filter: #Predicate<BodyMeasurement> { $0.kindRaw == raw }, sort: \.date, order: .reverse)
    }

    var body: some View {
        List {
            Section {
                chart.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            Section {
                if entries.isEmpty {
                    Text("No entries yet. Tap + to add one.").foregroundStyle(Theme.textDim).listRowBackground(Color.clear)
                }
                ForEach(entries) { entry in
                    Button { editing = .existing(entry) } label: {
                        HStack {
                            Text(entry.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Text(MeasureFormat.value(entry.value, kind)).monospacedDigit().foregroundStyle(Theme.text)
                        }
                        .frame(minHeight: 36)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Theme.cardBorder)
                    .swipeActions {
                        Button("Delete", role: .destructive) { pendingDelete = entry }
                    }
                }
            } header: {
                GroupLabel("Entries")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(kind.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = .new } label: { Image(systemName: "plus") }.accessibilityLabel("Add entry")
            }
        }
        .sheet(item: $editing) { target in
            switch target {
            case .new: MeasureEntrySheet(kind: kind, entry: nil, lastValue: entries.first?.value)
            case .existing(let m): MeasureEntrySheet(kind: kind, entry: m, lastValue: nil)
            }
        }
        .confirmationDialog("Delete this entry?", isPresented: Binding(get: { pendingDelete != nil },
                                                                        set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { m in
            Button("Delete", role: .destructive) {
                context.delete(m); context.saveOrReport()
                pendingDelete = nil
            }
        }
    }

    @ViewBuilder private var chart: some View {
        if entries.count < 2 {
            Text(entries.isEmpty ? "Add entries to see a chart." : "Add one more entry to see a chart.")
                .font(.subheadline).foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            let values = entries.map { MeasureFormat.shown($0.value, kind) }
            let lo = values.min() ?? 0, hi = values.max() ?? 0
            let pad = max((hi - lo) * 0.15, 0.5)
            Chart(entries) { e in
                LineMark(x: .value("Date", e.date), y: .value(MeasureFormat.unit(kind), MeasureFormat.shown(e.value, kind)))
                    .foregroundStyle(Theme.tabAccent)
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Date", e.date), y: .value(MeasureFormat.unit(kind), MeasureFormat.shown(e.value, kind)))
                    .foregroundStyle(Theme.tabAccent)
                    .symbolSize(30)
            }
            .chartYScale(domain: (lo - pad)...(hi + pad))
            .chartXScale(range: .plotDimension(padding: 10))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Theme.cardBorder)
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Theme.textDim)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(Theme.cardBorder)
                    AxisValueLabel().foregroundStyle(Theme.textDim)
                }
            }
            .frame(height: 200)
        }
    }
}

/// Add or edit one entry: value + date.
private struct MeasureEntrySheet: View {
    let kind: MeasurementKind
    let entry: BodyMeasurement?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var text: String
    @State private var date: Date
    @State private var confirmDelete = false
    @FocusState private var focused: Bool

    init(kind: MeasurementKind, entry: BodyMeasurement?, lastValue: Double?) {
        self.kind = kind
        self.entry = entry
        // Plain digits with the phone's decimal separator: grouped text ("1.025,5") and a comma stripped as grouping
        // ("102,5" -> "1025") broke decimal-comma regions.
        let start = (entry?.value ?? lastValue).map { Fmt.localDecimal(Fmt.plain(MeasureFormat.shown($0, kind))) } ?? ""
        _text = State(initialValue: start)
        untouched = (start, entry?.value ?? lastValue)
        _date = State(initialValue: entry?.date ?? Date())
    }

    /// The starting text and the stored value it came from: saved unchanged it keeps that value (no kg/cm rounding).
    private let untouched: (text: String, value: Double?)

    /// Stored units (lb, %, in); typed in the chosen ones.
    private var value: Double? {
        if text == untouched.text, let v = untouched.value { return v }
        // Same 2,000 cap as set weights: "82,500" read as 82500 kg can't be saved by mistake.
        return ValueLimits.parseWeight(text).flatMap { $0 > 0 ? ValueLimits.valid(kind.stored($0, .current, .current), ValueLimits.weight) : nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    TextField("Value", text: $text)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .font(.title3.weight(.semibold))
                    Text(MeasureFormat.unit(kind)).foregroundStyle(Theme.textDim)
                }
                .listRowBackground(Theme.card)
                DatePicker("Date", selection: $date, in: ...Date.now.addingTimeInterval(86400))
                    .listRowBackground(Theme.card)
                if entry != nil {
                    Button("Delete entry", role: .destructive) { confirmDelete = true }.foregroundStyle(Theme.danger)
                        .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(entry == nil ? "New \(kind.displayName)" : kind.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(value == nil) }
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let entry { context.delete(entry); context.saveOrReport() }
                    dismiss()
                }
            }
            .onAppear { focused = entry == nil }
        }
        .presentationDetents([.medium])
        .presentationBackground(Theme.bg)
    }

    private func save() {
        guard let value else { return }
        if let entry {
            entry.value = value
            entry.date = date
        } else {
            context.insert(BodyMeasurement(kind: kind, value: value, date: date))
        }
        context.saveOrReport()
        dismiss()
    }
}
