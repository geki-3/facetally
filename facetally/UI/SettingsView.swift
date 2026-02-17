import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var container: DIContainer

    @State private var subjectPriorityEnabled = true
    @State private var topN = 2
    @State private var statusMessage: String?

    var body: some View {
        Form {
            Section("Counting") {
                Toggle("Subject Priority", isOn: $subjectPriorityEnabled)
                Stepper(value: $topN, in: 1...10) {
                    Text("Top N Faces: \(topN)")
                }
            }

            Section {
                Button("Save") {
                    save()
                }
            }

            if let statusMessage {
                Section("Status") {
                    Text(statusMessage)
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            let settings = container.settingsStore.load()
            subjectPriorityEnabled = settings.subjectPriorityEnabled
            topN = settings.topN
        }
    }

    private func save() {
        container.settingsStore.setSubjectPriorityEnabled(subjectPriorityEnabled)
        container.settingsStore.setTopN(topN)

        if let eventId = container.selectedEventId {
            do {
                try container.clusterRepository.rebuildCounts(
                    eventId: eventId,
                    subjectPriorityEnabled: subjectPriorityEnabled,
                    topN: topN
                )
                statusMessage = "Saved and re-counted clusters"
            } catch {
                statusMessage = "Saved, but recount failed: \(error.localizedDescription)"
            }
        } else {
            statusMessage = "Saved"
        }
    }
}
