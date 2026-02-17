import SwiftUI

struct MergeClusterPickerView: View {
    let currentClusterId: String
    let clusters: [PersonCluster]
    let onMerge: (String) -> Void

    @State private var selectedTargetId: String = ""

    private var mergeTargets: [PersonCluster] {
        clusters.filter { $0.id != currentClusterId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Merge Into", selection: $selectedTargetId) {
                Text("Select target").tag("")
                ForEach(mergeTargets) { cluster in
                    Text(cluster.safeDisplayName).tag(cluster.id)
                }
            }

            Button("Merge Current Cluster") {
                onMerge(selectedTargetId)
            }
            .disabled(selectedTargetId.isEmpty)
        }
        .onAppear {
            if selectedTargetId.isEmpty {
                selectedTargetId = mergeTargets.first?.id ?? ""
            }
        }
    }
}

struct SplitFacesView: View {
    let faces: [Face]
    @Binding var selectedFaceIds: Set<String>
    let onSplit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Select mis-clustered faces and move them to a new cluster.")
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach(faces.prefix(50)) { face in
                Toggle(isOn: binding(for: face.id)) {
                    HStack {
                        Text(face.id.prefix(8))
                        Spacer()
                        Text(String(format: "%.4f", face.faceArea))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Button("Split Selected Faces") {
                onSplit()
            }
            .disabled(selectedFaceIds.isEmpty)
        }
    }

    private func binding(for faceId: String) -> Binding<Bool> {
        Binding(
            get: { selectedFaceIds.contains(faceId) },
            set: { isSelected in
                if isSelected {
                    selectedFaceIds.insert(faceId)
                } else {
                    selectedFaceIds.remove(faceId)
                }
            }
        )
    }
}
