import GymCore
import SwiftData
import SwiftUI

/// Every finished workout as one CSV file in the layout Strong uses, handed to the share sheet.
struct ExportDataView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private struct Overview {
        let workouts: Int
        let first: Date, last: Date
    }

    private struct ExportedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    @State private var overview: Overview?
    @State private var isLoaded = false
    @State private var progress: Double?
    @State private var file: ExportedFile?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let overview {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(overview.workouts.formatted()).heroFigure()
                            Text("\(overview.workouts == 1 ? "workout" : "workouts") · \(Self.day(overview.first)) to \(Self.day(overview.last))")
                                .rowSub()
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("exportCount")
                    } else if isLoaded {
                        Text("No finished workouts yet").sectionTitle()
                    } else {
                        ProgressView()
                    }
                    Text("One CSV file with every set, rest and note. It has the same layout as a Strong export, and GymLog can import it again. Templates, measurements and photos are not in it; a backup has those.")
                        .captionText()
                    VStack(alignment: .leading, spacing: 12) {
                        if let progress {
                            ProgressView(value: progress) {
                                Text("Exporting… \(Int(progress * 100))%").appFont(15, mono: true).foregroundStyle(Theme.textDim)
                            }
                            .frame(minHeight: 52) // the button's place
                        } else {
                            Button("Export CSV", action: export)
                                .buttonStyle(.primary)
                                .disabled(overview == nil)
                                .opacity(overview == nil ? 0.4 : 1)
                                .accessibilityIdentifier("exportCSV")
                        }
                        if let error {
                            Label("Couldn't export your workouts. \(error)", systemImage: "exclamationmark.triangle.fill")
                                .appFont(15).foregroundStyle(Theme.danger)
                                .accessibilityIdentifier("exportError")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.margin)
            }
            .background(Theme.bg)
            .navigationTitle("Export data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetCloseItem { dismiss() } }
            .task { load() }
            .sheet(item: $file) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.bg)
    }

    private static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    private func load() {
        func edge(_ order: SortOrder) -> Date? {
            var d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: order)])
            d.fetchLimit = 1
            return (try? context.fetch(d))?.first?.startedAt
        }
        let count = (try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))) ?? 0
        if count > 0, let first = edge(.forward), let last = edge(.reverse) {
            overview = Overview(workouts: count, first: first, last: last)
        } else {
            overview = nil
        }
        isLoaded = true
    }

    private func export() {
        guard progress == nil else { return }
        progress = 0
        error = nil
        let container = context.container
        let day = Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let url = FileManager.default.temporaryDirectory.appending(path: "GymLog export \(day).csv")
        Task {
            do {
                let result = try await StrongCSVExporter.write(container, to: url, weightUnit: .current) { value in
                    Task { @MainActor in if let now = progress { progress = max(now, value) } }
                }
                file = ExportedFile(url: result.url)
            } catch {
                self.error = error.localizedDescription
            }
            progress = nil
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
