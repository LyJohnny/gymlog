import GymCore
import SwiftUI

/// Templates in the phone's order; tap starts one on the phone.
struct TemplateListView: View {
    let store: WatchStore

    var body: some View {
        NavigationStack {
            List {
                if !store.isReachable, !store.snapshot.templates.isEmpty {
                    PhoneStatusLabel(isReachable: false, detail: "Workouts start when it is back.")
                        .listRowBackground(Color.clear)
                }
                if store.snapshot.templates.isEmpty {
                    Text(store.isReachable ? "No templates yet. Make one on your iPhone." : "Open GymLog on your iPhone to load templates.")
                        .font(.footnote)
                        .foregroundStyle(WatchTheme.textDim)
                        .listRowBackground(Color.clear)
                }
                ForEach(store.snapshot.templates) { template in
                    // Repeated taps are harmless: the phone keeps the workout that is already running.
                    Button { store.send(.startTemplate(id: template.id)) } label: { row(template) }
                        .listRowBackground(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(WatchTheme.card))
                }
            }
            .navigationTitle("GymLog")
        }
    }

    private func row(_ template: WatchSnapshot.Template) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(template.name)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(2)
                Spacer(minLength: 4)
                if store.startingTemplateID == template.id { ProgressView().frame(width: 18) }
            }
            if !template.summary.isEmpty {
                Text(template.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(WatchTheme.textDim)
                    .lineLimit(1)
            }
            Text(status(template))
                .font(.system(size: 12))
                .foregroundStyle(WatchTheme.textDim)
        }
        .padding(.vertical, 4)
    }

    private func status(_ template: WatchSnapshot.Template) -> String {
        if store.startingTemplateID == template.id { return store.isReachable ? "Starting" : "Waiting for iPhone" }
        return template.lastPerformedAt.map { Fmt.relative($0) } ?? "Never"
    }
}
