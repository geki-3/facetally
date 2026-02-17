import SwiftUI

struct AppRoot: View {
    @EnvironmentObject private var container: DIContainer

    var body: some View {
        NavigationSplitView {
            EventListView(selectedEventId: $container.selectedEventId)
        } detail: {
            if let eventId = container.selectedEventId,
               let event = try? container.eventRepository.fetchEvent(id: eventId) {
                TabView {
                    AnalysisView(event: event)
                        .tabItem {
                            Label("Analysis", systemImage: "waveform.path.ecg")
                        }

                    PersonListView(event: event)
                        .tabItem {
                            Label("People", systemImage: "person.3")
                        }

                    SettingsView()
                        .tabItem {
                            Label("Settings", systemImage: "gear")
                        }
                }
                .navigationTitle(event.name)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.rectangle.stack")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Select or create an event")
                        .font(.headline)
                }
            }
        }
    }
}
