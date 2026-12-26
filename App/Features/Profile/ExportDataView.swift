import GymCore
import SwiftData
import SwiftUI

/// Every finished workout as one CSV file in the layout Strong uses, handed to the share sheet.
struct ExportDataView: View {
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
        List {
            Section {
                if let overview {
                    LabeledContent("Workouts", value: overview.workouts.formatted())
                        .accessibilityIdentifier("exportCount")
                    LabeledContent("From", value: overview.first.formatted(date: .abbreviated, time: .omitted))
                    LabeledContent("To", value: overview.last.formatted(date: .abbreviated, time: .omitted))
                } else if isLoaded {
                    Text("No finished workouts yet").foregroundStyle(.secondary)
                } else {
                    LabeledContent("Workouts") { ProgressView() }
                }
            } footer: {
                Text("One CSV file with every set, rest and note. It has the same layout as a Strong export, and GymLog can import it again. Templates, measurements and photos are not in it; a backup has those.")
            }
            Section {
                Button(action: export) {
                    if let progress {
                        ProgressView(value: progress) {
                            Text("Exporting… \(Int(progress * 100))%").monospacedDigit()
                        }
                    } else {
                        Label("Export CSV", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .disabled(overview == nil || progress != nil)
                .accessibilityIdentifier("exportCSV")
            } footer: {
                if let error {
                    Label("Couldn't export your workouts. \(error)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("exportError")
                }
            }
        }
        .navigationTitle("Export data")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
        .sheet(item: $file) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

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
                let result = try await StrongCSVExporter.write(container, to: url) { value in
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
