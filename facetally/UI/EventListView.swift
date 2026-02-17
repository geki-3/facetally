import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct EventListView: View {
    @EnvironmentObject private var container: DIContainer
    @Binding var selectedEventId: String?

    @State private var events: [Event] = []
    @State private var showingNewEventFlow = false
    @State private var showingReselectFolderPicker = false
    @State private var reselectTargetEventId: String?
    @State private var reselectErrorMessage: String?

    var body: some View {
        List(selection: $selectedEventId) {
            if let accessErrorMessage {
                Section("Access Error") {
                    Text(accessErrorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)

                    Button("フォルダを再選択") {
                        guard let selectedEventId else {
                            return
                        }
                        reselectTargetEventId = selectedEventId
                        showingReselectFolderPicker = true
                    }
                }
            }

            if let reselectErrorMessage {
                Section("Error") {
                    Text(reselectErrorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            ForEach(events) { event in
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.name)
                        .font(.headline)
                    Text(event.folderDisplayPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .tag(Optional(event.id))
            }
            .onDelete(perform: delete)
        }
        .navigationTitle("Events")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingNewEventFlow = true
                } label: {
                    Label("New Event", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingNewEventFlow) {
            NewEventFlowView {
                loadEvents()
            }
            .environmentObject(container)
        }
        .sheet(isPresented: $showingReselectFolderPicker) {
            EventFolderPicker { url in
                applyReselectedFolder(url)
            }
        }
        .onAppear {
            loadEvents()
        }
    }

    private func loadEvents() {
        do {
            events = try container.eventRepository.fetchEvents()
            if selectedEventId == nil {
                selectedEventId = events.first?.id
            }
        } catch {
            print("Failed to load events: \(error)")
        }
    }

    private func delete(offsets: IndexSet) {
        for index in offsets {
            container.deleteEvent(events[index])
        }
        loadEvents()
    }

    private var accessErrorMessage: String? {
        guard let selectedEventId else {
            return nil
        }
        guard container.analysisQueue.folderAccessErrorEventId == selectedEventId else {
            return nil
        }
        return container.analysisQueue.folderAccessErrorMessage
    }

    private func applyReselectedFolder(_ url: URL) {
        guard let eventId = reselectTargetEventId else {
            return
        }

        do {
            let bookmark = try container.bookmarkStore.createFolderBookmark(url: url)
            try container.eventRepository.updateFolderBookmark(eventId: eventId, bookmark: bookmark)
            container.analysisQueue.clearFolderAccessError(for: eventId)
            reselectErrorMessage = nil
            loadEvents()
        } catch {
            reselectErrorMessage = error.localizedDescription
        }
    }
}

private struct EventFolderPicker: UIViewControllerRepresentable {
    let onSelect: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onSelect: (URL) -> Void

        init(onSelect: @escaping (URL) -> Void) {
            self.onSelect = onSelect
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let first = urls.first else {
                return
            }
            onSelect(first)
        }
    }
}
