import Foundation

final class ClusterCache {
    struct ClusterEntry {
        let clusterId: String
        let repEmbeddingsData: Data
        let centroidEmbeddingData: Data
        let displayName: String?
    }

    private let stateQueue = DispatchQueue(label: "facetally.cluster.cache.state")
    private var clustersById: [String: PersonCluster]

    init(clusters: [PersonCluster]) {
        self.clustersById = Dictionary(uniqueKeysWithValues: clusters.map { ($0.id, $0) })
    }

    func snapshotClusters() -> [PersonCluster] {
        stateQueue.sync {
            Array(clustersById.values)
        }
    }

    func snapshotEntries() -> [ClusterEntry] {
        stateQueue.sync {
            clustersById.values.map { cluster in
                ClusterEntry(
                    clusterId: cluster.id,
                    repEmbeddingsData: cluster.repEmbeddingsData,
                    centroidEmbeddingData: cluster.centroidEmbeddingData,
                    displayName: cluster.displayName
                )
            }
        }
    }

    func upsertClusters(_ clusters: [PersonCluster]) {
        guard !clusters.isEmpty else {
            return
        }

        stateQueue.sync {
            for cluster in clusters {
                clustersById[cluster.id] = cluster
            }
        }
    }
}
