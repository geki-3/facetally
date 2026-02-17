import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct NewEventFlowView: View {
    @EnvironmentObject private var container: DIContainer
    @Environment(\.dismiss) private var dismiss

    @State private var eventName = ""
    @State private var selectedFolderURL: URL?
    @State private var showingFolderPicker = false
    @State private var errorMessage: String?
    @State private var isCreating = false

    let onCreated: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Event") {
                    TextField("Event name", text: $eventName)

                    Button {
                        showingFolderPicker = true
                    } label: {
                        HStack {
                            Text("Select Folder")
                            Spacer()
                            Text(selectedFolderURL?.path ?? "Not selected")
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Section {
                    Button("Create Event") {
                        createEvent()
                    }
                    .disabled(eventName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedFolderURL == nil || isCreating)
                }

                if let errorMessage {
                    Section("Error") {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("New Event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingFolderPicker) {
                FolderPicker { url in
                    selectedFolderURL = url
                }
            }
        }
    }

    private func createEvent() {
        guard let folderURL = selectedFolderURL else {
            return
        }

        isCreating = true
        errorMessage = nil

        Task {
            do {
                let bookmark = try container.bookmarkStore.createFolderBookmark(url: folderURL)
                let event = try container.eventRepository.createEvent(
                    name: eventName.trimmingCharacters(in: .whitespacesAndNewlines),
                    folderBookmark: bookmark,
                    folderDisplayPath: folderURL.path
                )

                try container.bookmarkStore.withSecurityScopedAccess(url: folderURL) {
                    _ = try container.folderScanner.scan(eventId: event.id, folderURL: folderURL)
                }

                await MainActor.run {
                    container.selectedEventId = event.id
                    onCreated()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                }
            }

            await MainActor.run {
                isCreating = false
            }
        }
    }
}

private struct FolderPicker: UIViewControllerRepresentable {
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
