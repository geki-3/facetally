import Foundation

final class ClusteringEngine {
    private let faceRepository: FaceRepository
    private let clusterRepository: ClusterRepository
    private let photoRepository: PhotoRepository
    private let visionFaceService: VisionFaceService
    private let settingsStore: SettingsStore

    private let thresholdAssign: Double
    private let thresholdSuggest: Double
    private let repCount: Int

    init(
        faceRepository: FaceRepository,
        clusterRepository: ClusterRepository,
        photoRepository: PhotoRepository,
        visionFaceService: VisionFaceService,
        settingsStore: SettingsStore,
        thresholdAssign: Double,
        thresholdSuggest: Double,
        repCount: Int
    ) {
        self.faceRepository = faceRepository
        self.clusterRepository = clusterRepository
        self.photoRepository = photoRepository
        self.visionFaceService = visionFaceService
        self.settingsStore = settingsStore
        self.thresholdAssign = thresholdAssign
        self.thresholdSuggest = thresholdSuggest
        self.repCount = repCount
    }

    func assignFaces(
        eventId: String,
        photoId: String,
        faces: [FaceCandidate],
        clusterCache: ClusterCache
    ) throws {
        var clusters = Dictionary(uniqueKeysWithValues: clusterCache.snapshotClusters().map { ($0.id, $0) })
        var clusterEntries = clusters.values.map(clusterEntry(from:))
        var entryIndexByClusterId = Dictionary(
            uniqueKeysWithValues: clusterEntries.enumerated().map { (index, entry) in
                (entry.clusterId, index)
            }
        )
        var updatedClusterIds: Set<String> = []
        var outputFaces: [Face] = []
        let now = Date()

        for candidate in faces {
            let assignment = try closestCluster(
                embeddingData: candidate.embeddingData,
                cache: clusterCache,
                localEntries: clusterEntries
            )
            let clusterId: String

            if let assignment, assignment.distance <= thresholdAssign {
                clusterId = assignment.clusterId
            } else {
                let newCluster = makeNewCluster(eventId: eventId, seed: candidate, createdAt: now)
                clusters[newCluster.id] = newCluster
                let newEntry = clusterEntry(from: newCluster)
                entryIndexByClusterId[newCluster.id] = clusterEntries.count
                clusterEntries.append(newEntry)
                clusterId = newCluster.id
                updatedClusterIds.insert(newCluster.id)
            }

            let faceId = UUID().uuidString
            let face = Face(
                id: faceId,
                eventId: eventId,
                photoId: photoId,
                boundingBoxX: Double(candidate.boundingBox.origin.x),
                boundingBoxY: Double(candidate.boundingBox.origin.y),
                boundingBoxW: Double(candidate.boundingBox.size.width),
                boundingBoxH: Double(candidate.boundingBox.size.height),
                faceArea: candidate.area,
                quality: candidate.quality,
                embeddingData: candidate.embeddingData,
                clusterId: clusterId
            )
            outputFaces.append(face)

            if var cluster = clusters[clusterId] {
                cluster.faceCount += 1
                cluster.lastSeenAt = now
                if cluster.coverFaceId == nil {
                    cluster.coverFaceId = faceId
                }
                cluster.repEmbeddingsData = updatedRepEmbeddings(
                    from: cluster.repEmbeddingsData,
                    newSample: EmbeddingSample(embeddingData: candidate.embeddingData, quality: candidate.quality)
                )
                clusters[clusterId] = cluster
                updatedClusterIds.insert(clusterId)

                let updatedEntry = clusterEntry(from: cluster)
                if let entryIndex = entryIndexByClusterId[clusterId] {
                    clusterEntries[entryIndex] = updatedEntry
                } else {
                    entryIndexByClusterId[clusterId] = clusterEntries.count
                    clusterEntries.append(updatedEntry)
                }
            }
        }

        let settings = settingsStore.load()
        let sortedFaces = outputFaces.sorted { $0.faceArea > $1.faceArea }
        let countedFaces = settings.subjectPriorityEnabled
            ? Array(sortedFaces.prefix(max(1, settings.topN)))
            : sortedFaces

        let countedClusterIds = Set(countedFaces.map(\.clusterId))
        for clusterId in countedClusterIds {
            if var cluster = clusters[clusterId] {
                cluster.photoCount += 1
                clusters[clusterId] = cluster
                updatedClusterIds.insert(clusterId)

                let updatedEntry = clusterEntry(from: cluster)
                if let entryIndex = entryIndexByClusterId[clusterId] {
                    clusterEntries[entryIndex] = updatedEntry
                } else {
                    entryIndexByClusterId[clusterId] = clusterEntries.count
                    clusterEntries.append(updatedEntry)
                }
            }
        }

        try faceRepository.deleteFaces(photoId: photoId)
        try faceRepository.insertFaces(outputFaces)

        let clustersToPersist = updatedClusterIds.compactMap { clusters[$0] }
        try clusterRepository.upsertClusters(clustersToPersist)
        clusterCache.upsertClusters(clustersToPersist)
        try photoRepository.updateAnalysisResult(photoId: photoId, status: .done, faceCount: outputFaces.count)
    }

    func mergeClusters(eventId: String, sourceId: String, targetId: String) throws {
        try clusterRepository.mergeClusters(eventId: eventId, sourceId: sourceId, targetId: targetId, repCount: repCount)
        let settings = settingsStore.load()
        try clusterRepository.rebuildCounts(
            eventId: eventId,
            subjectPriorityEnabled: settings.subjectPriorityEnabled,
            topN: settings.topN
        )
    }

    @discardableResult
    func splitFacesIntoNewCluster(eventId: String, faceIds: [String], displayName: String?) throws -> String {
        guard let firstFaceId = faceIds.first,
              let seed = try faceRepository.fetchFace(id: firstFaceId)
        else {
            throw NSError(domain: "ClusteringEngine", code: 1, userInfo: [NSLocalizedDescriptionKey: "No seed face"])
        }

        let samples = [EmbeddingSample(embeddingData: seed.embeddingData, quality: seed.quality)]
        let repData = try JSONEncoder().encode(samples)

        let cluster = PersonCluster(
            id: UUID().uuidString,
            eventId: eventId,
            displayName: displayName,
            coverFaceId: seed.id,
            centroidEmbeddingData: seed.embeddingData,
            repEmbeddingsData: repData,
            photoCount: 0,
            faceCount: 0,
            lastSeenAt: Date()
        )

        try clusterRepository.upsertCluster(cluster)
        try faceRepository.updateCluster(faceIds: faceIds, clusterId: cluster.id)

        let settings = settingsStore.load()
        try clusterRepository.rebuildCounts(
            eventId: eventId,
            subjectPriorityEnabled: settings.subjectPriorityEnabled,
            topN: settings.topN
        )

        return cluster.id
    }

    func suggestMergeCandidates(eventId: String) throws -> [(lhs: PersonCluster, rhs: PersonCluster, distance: Float)] {
        let clusters = try clusterRepository.fetchClusters(eventId: eventId)
        guard clusters.count > 1 else {
            return []
        }

        var candidates: [(lhs: PersonCluster, rhs: PersonCluster, distance: Float)] = []
        for i in 0..<(clusters.count - 1) {
            for j in (i + 1)..<clusters.count {
                guard
                    let lhs = decodeRepEmbeddings(from: clusters[i].repEmbeddingsData).first,
                    let rhs = decodeRepEmbeddings(from: clusters[j].repEmbeddingsData).first
                else {
                    continue
                }

                do {
                    let distance = try visionFaceService.distance(between: lhs.embeddingData, and: rhs.embeddingData)
                    if Double(distance) <= thresholdSuggest {
                        candidates.append((clusters[i], clusters[j], distance))
                    }
                } catch {
                    continue
                }
            }
        }

        return candidates.sorted { $0.distance < $1.distance }
    }

    private func makeNewCluster(eventId: String, seed: FaceCandidate, createdAt: Date) -> PersonCluster {
        let sample = EmbeddingSample(embeddingData: seed.embeddingData, quality: seed.quality)
        let repData = (try? JSONEncoder().encode([sample])) ?? Data()
        return PersonCluster(
            id: UUID().uuidString,
            eventId: eventId,
            displayName: nil,
            coverFaceId: nil,
            centroidEmbeddingData: seed.embeddingData,
            repEmbeddingsData: repData,
            photoCount: 0,
            faceCount: 0,
            lastSeenAt: createdAt
        )
    }

    private func closestCluster(
        embeddingData: Data,
        cache: ClusterCache,
        localEntries: [ClusterCache.ClusterEntry]? = nil
    ) throws -> (clusterId: String, distance: Double)? {
        var best: (clusterId: String, distance: Double)?
        let clusterEntries = localEntries ?? cache.snapshotEntries()

        for cluster in clusterEntries {
            let reps = decodeRepEmbeddings(from: cluster.repEmbeddingsData)
            let comparisonSet = reps.isEmpty
                ? [EmbeddingSample(embeddingData: cluster.centroidEmbeddingData, quality: 1.0)]
                : reps

            for rep in comparisonSet {
                do {
                    let distance = try visionFaceService.distance(between: embeddingData, and: rep.embeddingData)
                    let value = Double(distance)
                    if best == nil || value < best!.distance {
                        best = (cluster.clusterId, value)
                    }
                } catch {
                    continue
                }
            }
        }

        return best
    }

    private func decodeRepEmbeddings(from data: Data) -> [EmbeddingSample] {
        (try? JSONDecoder().decode([EmbeddingSample].self, from: data)) ?? []
    }

    private func updatedRepEmbeddings(from data: Data, newSample: EmbeddingSample) -> Data {
        var samples = decodeRepEmbeddings(from: data)
        samples.append(newSample)

        let deduplicated = samples.reduce(into: [String: EmbeddingSample]()) { dictionary, sample in
            let key = sample.embeddingData.base64EncodedString()
            if let current = dictionary[key] {
                dictionary[key] = current.quality >= sample.quality ? current : sample
            } else {
                dictionary[key] = sample
            }
        }

        let selected = deduplicated.values.sorted { $0.quality > $1.quality }.prefix(repCount)
        return (try? JSONEncoder().encode(Array(selected))) ?? data
    }

    private func clusterEntry(from cluster: PersonCluster) -> ClusterCache.ClusterEntry {
        ClusterCache.ClusterEntry(
            clusterId: cluster.id,
            repEmbeddingsData: cluster.repEmbeddingsData,
            centroidEmbeddingData: cluster.centroidEmbeddingData,
            displayName: cluster.displayName
        )
    }
}
