import SwiftUI

struct AnalysisView: View {
    @EnvironmentObject private var container: DIContainer
    let event: Event

    @State private var isStarted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let progress = container.analysisQueue.progress
            let completed = progress.analyzedCount + progress.failedCount
            let total = max(progress.totalCount, 1)

            ProgressView(value: Double(completed), total: Double(total))
            Text("\(completed) / \(progress.totalCount) processed")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button("Start") {
                    container.analysisQueue.start(eventId: event.id)
                    isStarted = true
                }

                Button("Pause") {
                    container.analysisQueue.pause()
                }
                .disabled(!isStarted)

                Button("Resume") {
                    container.analysisQueue.resume()
                }
                .disabled(!isStarted)

                Button("Stop") {
                    container.analysisQueue.stop()
                    isStarted = false
                }
                .disabled(!isStarted)
            }
            .buttonStyle(.bordered)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                metricCard(title: "Pending", value: progress.pendingCount)
                metricCard(title: "Cached", value: progress.cachedCount)
                metricCard(title: "Analyzing", value: progress.analyzingCount)
                metricCard(title: "Done", value: progress.analyzedCount)
                metricCard(title: "Failed", value: progress.failedCount)
                metricCard(title: "Clusters", value: progress.clusterCount)
                metricCard(title: "Faces", value: progress.faceCount)
            }

            Text("Failures")
                .font(.headline)

            List(filteredFailedAssets) { asset in
                VStack(alignment: .leading, spacing: 4) {
                    Text(asset.relativePath)
                        .lineLimit(1)
                    Text(asset.errorMessage ?? "Unknown error")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .onAppear {
            container.analysisQueue.stop()
            isStarted = false
        }
    }

    private var filteredFailedAssets: [Asset] {
        container.analysisQueue.failedAssets.filter { $0.eventId == event.id }
    }

    @ViewBuilder
    private func metricCard(title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(value)")
                .font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }
}
