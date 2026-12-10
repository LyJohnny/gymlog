import Charts
import GymCore
import SwiftData
import SwiftUI

struct MeasureView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyMeasurement.date, order: .reverse) private var entries: [BodyMeasurement]
    @State private var path: [MeasurementKind] = []

    init() {
        #if DEBUG
        MeasureDebug.selectTabIfRequested()
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(MeasurementKind.allCases, id: \.self) { kind in
                    NavigationLink(value: kind) { row(kind) }
                        .listRowBackground(Theme.bg)
                        .listRowSeparatorTint(Theme.cardBorder)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Measure")
            .navigationDestination(for: MeasurementKind.self) { MeasureDetailView(kind: $0) }
            .task {
                #if DEBUG
                MeasureDebug.seedIfRequested(context: context)
                if UserDefaults.standard.string(forKey: "gymlogScreen") == "measureDetail", path.isEmpty { path = [.bodyWeight] }
                #endif
            }
        }
    }

    private func row(_ kind: MeasurementKind) -> some View {
        let latest = entries.first { $0.kindRaw == kind.rawValue }
        return HStack {
            Text(kind.displayName)
            Spacer()
            if let latest {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(MeasureFormat.value(latest.value, kind)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text(latest.date.formatted(.dateTime.month(.abbreviated).day().year()))
                        .font(.caption).foregroundStyle(Theme.textDim)
                }
            } else {
                Text("No entries").font(.subheadline).foregroundStyle(Theme.textDim)
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: 44)
    }
}

enum MeasureFormat {
    /// 182.4 -> "182.4 lb", 15 -> "15%", 32.5 -> "32.5 in".
    static func value(_ v: Double, _ kind: MeasurementKind) -> String {
        kind.unit == "%" ? "\(Fmt.weight(v))%" : "\(Fmt.weight(v)) \(kind.unit)"
    }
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
                chart.listRowBackground(Theme.bg).listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            Section("Entries") {
                if entries.isEmpty {
                    Text("No entries yet. Tap + to add one.").foregroundStyle(Theme.textDim).listRowBackground(Theme.bg)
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
                    .listRowBackground(Theme.bg)
                    .listRowSeparatorTint(Theme.cardBorder)
                    .swipeActions {
                        Button("Delete", role: .destructive) { pendingDelete = entry }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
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
                context.delete(m); try? context.save()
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
            let values = entries.map(\.value)
            let lo = values.min() ?? 0, hi = values.max() ?? 0
            let pad = max((hi - lo) * 0.15, 0.5)
            Chart(entries) { e in
                LineMark(x: .value("Date", e.date), y: .value(kind.unit, e.value))
                    .foregroundStyle(Theme.accent)
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Date", e.date), y: .value(kind.unit, e.value))
                    .foregroundStyle(Theme.accent)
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
        _text = State(initialValue: (entry?.value ?? lastValue).map { Fmt.weight($0).replacingOccurrences(of: ",", with: "") } ?? "")
        _date = State(initialValue: entry?.date ?? Date())
    }

    private var value: Double? { Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    TextField("Value", text: $text)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .font(.title3.weight(.semibold))
                    Text(kind.unit).foregroundStyle(Theme.textDim)
                }
                DatePicker("Date", selection: $date, in: ...Date.now.addingTimeInterval(86400))
                if entry != nil {
                    Button("Delete entry", role: .destructive) { confirmDelete = true }.foregroundStyle(Theme.danger)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(entry == nil ? "New \(kind.displayName)" : kind.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(value == nil) }
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let entry { context.delete(entry); try? context.save() }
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
        try? context.save()
        dismiss()
    }
}
