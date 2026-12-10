import GymCore
import SwiftUI

/// Templates in the phone's order; tap starts one on the phone.
struct TemplateListView: View {
    let store: WatchStore

    var body: some View {
        NavigationStack {
            List {
                PhoneStatusLabel(isReachable: store.isReachable)
                    .listRowBackground(Color.clear)
                if store.snapshot.templates.isEmpty {
                    Text(store.isReachable ? "No templates yet. Make one on your iPhone." : "Open GymLog on your iPhone to load templates.")
                        .font(.footnote)
                        .foregroundStyle(WatchTheme.textDim)
                        .listRowBackground(Color.clear)
                }
                ForEach(store.snapshot.templates) { template in
                    // Repeated taps are harmless: the phone keeps the workout that is already running.
                    Button { store.send(.startTemplate(id: template.id)) } label: { row(template) }
                }
            }
            .navigationTitle("GymLog")
        }
    }

    private func row(_ template: WatchSnapshot.Template) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(template.name)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(2)
                Spacer(minLength: 4)
                if store.startingTemplateID == template.id { ProgressView().frame(width: 18) }
            }
            if !template.summary.isEmpty {
                Text(template.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(WatchTheme.textDim)
                    .lineLimit(2)
            }
            Text(template.lastPerformedAt.map { Fmt.relative($0) } ?? "Never")
                .font(.system(size: 12))
                .foregroundStyle(WatchTheme.accent)
        }
        .padding(.vertical, 2)
    }
}
