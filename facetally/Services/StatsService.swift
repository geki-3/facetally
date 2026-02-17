import Foundation

enum PersonSortOrder: String, CaseIterable, Identifiable {
    case least
    case most
    case recent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .least:
            return "Fewest"
        case .most:
            return "Most"
        case .recent:
            return "Recent"
        }
    }
}

struct PersonListSummary {
    let median: Int
    let p10: Int
    let p90: Int
}

final class StatsService {
    private let clusterRepository: ClusterRepository

    init(clusterRepository: ClusterRepository) {
        self.clusterRepository = clusterRepository
    }

    func loadClusters(eventId: String, searchText: String, sortOrder: PersonSortOrder) throws -> [PersonCluster] {
        var clusters = try clusterRepository.fetchClusters(eventId: eventId)

        let normalized = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !normalized.isEmpty {
            clusters = clusters.filter { cluster in
                cluster.safeDisplayName.lowercased().contains(normalized)
                    || cluster.id.lowercased().contains(normalized)
            }
        }

        switch sortOrder {
        case .least:
            clusters.sort { $0.photoCount < $1.photoCount }
        case .most:
            clusters.sort { $0.photoCount > $1.photoCount }
        case .recent:
            clusters.sort { ($0.lastSeenAt ?? .distantPast) > ($1.lastSeenAt ?? .distantPast) }
        }

        return clusters
    }

    func summary(eventId: String) throws -> PersonListSummary {
        let counts = try clusterRepository.fetchClusters(eventId: eventId).map(\.photoCount).sorted()
        guard !counts.isEmpty else {
            return PersonListSummary(median: 0, p10: 0, p90: 0)
        }

        return PersonListSummary(
            median: percentile(counts, p: 0.5),
            p10: percentile(counts, p: 0.1),
            p90: percentile(counts, p: 0.9)
        )
    }

    private func percentile(_ values: [Int], p: Double) -> Int {
        guard !values.isEmpty else {
            return 0
        }

        let clipped = min(max(p, 0), 1)
        let index = Int(round(clipped * Double(values.count - 1)))
        return values[index]
    }
}
