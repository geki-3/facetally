import SwiftUI

struct PersonDetailView: View {
    @EnvironmentObject private var container: DIContainer
    @Environment(\.dismiss) private var dismiss

    let event: Event
    let clusterId: String

    @State private var cluster: PersonCluster?
    @State private var nameInput = ""
    @State private var allClusters: [PersonCluster] = []
    @State private var faces: [Face] = []
    @State private var photos: [ClusterPhotoRow] = []
    @State private var selectedFaceIds: Set<String> = []
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if let cluster {
                Section("Profile") {
                    TextField("Display name", text: $nameInput)
                    Button("Save Name") {
                        saveName()
                    }

                    HStack {
                        Text("Photos")
                        Spacer()
                        Text("\(cluster.photoCount)")
                            .monospacedDigit()
                    }

                    HStack {
                        Text("Faces")
                        Spacer()
                        Text("\(cluster.faceCount)")
                            .monospacedDigit()
                    }
                }

                Section("Merge") {
                    MergeClusterPickerView(
                        currentClusterId: cluster.id,
                        clusters: allClusters,
                        onMerge: { targetId in
                            merge(into: targetId)
                        }
                    )
                }

                Section("Split") {
                    SplitFacesView(
                        faces: faces,
                        selectedFaceIds: $selectedFaceIds,
                        onSplit: {
                            splitSelectedFaces()
                        }
                    )
                }

                Section("Photos") {
                    ForEach(photos) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.relativePath)
                                .lineLimit(1)
                            if let cache = row.cacheRelativePath {
                                Text(cache)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if let errorMessage {
                Section("Error") {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(cluster?.safeDisplayName ?? "Person")
        .onAppear {
            reload()
        }
    }

    private func reload() {
        do {
            cluster = try container.clusterRepository.fetchCluster(id: clusterId)
            nameInput = cluster?.displayName ?? ""
            allClusters = try container.clusterRepository.fetchClusters(eventId: event.id)
            faces = try container.faceRepository.fetchFaces(eventId: event.id, clusterId: clusterId)
            photos = try container.photoRepository.fetchClusterPhotos(clusterId: clusterId, eventId: event.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveName() {
        do {
            let normalized = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
            try container.clusterRepository.updateDisplayName(
                clusterId: clusterId,
                displayName: normalized.isEmpty ? nil : normalized
            )
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func merge(into targetId: String) {
        do {
            try container.clusteringEngine.mergeClusters(eventId: event.id, sourceId: clusterId, targetId: targetId)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func splitSelectedFaces() {
        let ids = Array(selectedFaceIds)
        guard !ids.isEmpty else {
            return
        }

        do {
            _ = try container.clusteringEngine.splitFacesIntoNewCluster(
                eventId: event.id,
                faceIds: ids,
                displayName: nil
            )
            selectedFaceIds.removeAll()
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
