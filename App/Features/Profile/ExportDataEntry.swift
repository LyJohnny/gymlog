import GymCore
import SwiftData
import SwiftUI

/// What Settings > Data > "Export data" opens, as a sheet. A stand-in with the old export (make the CSV, share it):
/// at merge, replace the whole `body` with `ExportDataView()` and delete the rest.
struct ExportDataEntry: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var exporting = false
    @State private var file: URL?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("One CSV file with every finished workout. It opens in any spreadsheet.").captionText()
                if let file {
                    ShareLink(item: file) { Text("Share \(file.lastPathComponent)").multilineTextAlignment(.center) }
                        .buttonStyle(.primary)
                } else {
                    Button(action: export) { if exporting { ProgressView().tint(Theme.onAccent) } else { Text("Export CSV") } }
                        .buttonStyle(.primary)
                        .disabled(exporting)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").appFont(15).foregroundStyle(Theme.danger)
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.margin)
            .background(Theme.bg)
            .navigationTitle("Export data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetCloseItem { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.bg)
    }

    private func export() {
        exporting = true
        error = nil
        let container = context.container
        Task {
            do {
                file = try await Task.detached(priority: .userInitiated) {
                    let csv = try StrongCSVExporter.export(context: ModelContext(container))
                    let day = Date().formatted(.iso8601.year().month().day())
                    let url = FileManager.default.temporaryDirectory.appending(path: "GymLog export \(day).csv")
                    try csv.write(to: url, atomically: true, encoding: .utf8)
                    return url
                }.value
            } catch {
                self.error = "Export failed: \(error.localizedDescription)"
            }
            exporting = false
        }
    }
}
