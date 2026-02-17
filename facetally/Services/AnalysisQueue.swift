import Foundation
import Combine

struct AnalysisProgress {
    var pendingCount: Int = 0
    var cachedCount: Int = 0
    var analyzingCount: Int = 0
    var analyzedCount: Int = 0
    var failedCount: Int = 0
    var clusterCount: Int = 0
    var faceCount: Int = 0

    var totalCount: Int {
        pendingCount + cachedCount + analyzingCount + analyzedCount + failedCount
    }
}

final class AnalysisQueue: ObservableObject {
    @Published private(set) var progress = AnalysisProgress()
    @Published private(set) var failedAssets: [Asset] = []
    @Published private(set) var folderAccessErrorMessage: String?
    @Published private(set) var folderAccessErrorEventId: String?

    private let eventRepository: EventRepository
    private let assetRepository: AssetRepository
    private let photoRepository: PhotoRepository
    private let faceRepository: FaceRepository
    private let clusterRepository: ClusterRepository
    private let bookmarkStore: BookmarkStore
    private let cacheImageGenerator: CacheImageGenerator
    private let visionFaceService: VisionFaceService
    private let clusteringEngine: ClusteringEngine

    private let workerQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "facetally.analysis.queue"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private let refreshQueue = DispatchQueue(label: "facetally.analysis.refresh")
    private let bookmarkStateQueue = DispatchQueue(label: "facetally.analysis.bookmark.state")
    private let clusterCacheStateQueue = DispatchQueue(label: "facetally.analysis.cluster.cache.state")

    private var refreshTimer: DispatchSourceTimer?
    private var currentEvent: Event?
    private var bookmarkDataByEventId: [String: Data] = [:]
    private var clusterCacheByEventId: [String: ClusterCache] = [:]

    init(
        eventRepository: EventRepository,
        assetRepository: AssetRepository,
        photoRepository: PhotoRepository,
        faceRepository: FaceRepository,
        clusterRepository: ClusterRepository,
        bookmarkStore: BookmarkStore,
        cacheImageGenerator: CacheImageGenerator,
        visionFaceService: VisionFaceService,
        clusteringEngine: ClusteringEngine
    ) {
        self.eventRepository = eventRepository
        self.assetRepository = assetRepository
        self.photoRepository = photoRepository
        self.faceRepository = faceRepository
        self.clusterRepository = clusterRepository
        self.bookmarkStore = bookmarkStore
        self.cacheImageGenerator = cacheImageGenerator
        self.visionFaceService = visionFaceService
        self.clusteringEngine = clusteringEngine
    }

    func start(eventId: String) {
        stop()

        do {
            let event = try prepareEventForAnalysis(eventId: eventId)
            currentEvent = event
            clearFolderAccessError(for: eventId)
            setBookmarkData(event.folderBookmark, for: event.id)
            try initializeClusterCache(eventId: event.id)
            try assetRepository.recoverInterruptedAnalyzingAssets(eventId: eventId)
            launchWorkers(for: event)
            startProgressRefresh(eventId: eventId)
            refreshProgress(eventId: eventId)
        } catch {
            setFolderAccessError(
                eventId: eventId,
                message: "フォルダにアクセスできません。フォルダを再選択してください。"
            )
            print("Failed to start analysis: \(error)")
        }
    }

    func pause() {
        workerQueue.isSuspended = true
    }

    func resume() {
        guard let event = currentEvent else {
            return
        }

        do {
            let prepared = try prepareEventForAnalysis(eventId: event.id)
            currentEvent = prepared
            clearFolderAccessError(for: prepared.id)
            setBookmarkData(prepared.folderBookmark, for: prepared.id)
            _ = try ensureClusterCache(eventId: prepared.id)
        } catch {
            setFolderAccessError(
                eventId: event.id,
                message: "フォルダにアクセスできません。フォルダを再選択してください。"
            )
            print("Failed to resume analysis: \(error)")
            return
        }

        if workerQueue.operations.isEmpty {
            launchWorkers(for: event)
        }
        workerQueue.isSuspended = false
    }

    func stop() {
        workerQueue.cancelAllOperations()
        workerQueue.isSuspended = false
        refreshTimer?.cancel()
        refreshTimer = nil
        if let eventId = currentEvent?.id {
            removeClusterCache(eventId: eventId)
        }
    }

    func clearFolderAccessError(for eventId: String? = nil) {
        DispatchQueue.main.async {
            if let eventId {
                guard self.folderAccessErrorEventId == eventId else {
                    return
                }
            }
            self.folderAccessErrorMessage = nil
            self.folderAccessErrorEventId = nil
        }
    }

    private func launchWorkers(for event: Event) {
        for _ in 0..<2 {
            let operation = BlockOperation()
            operation.addExecutionBlock { [weak self, weak operation] in
                guard let self, let operation else {
                    return
                }
                self.workerLoop(event: event, operation: operation)
            }
            workerQueue.addOperation(operation)
        }
    }

    private func workerLoop(event: Event, operation: BlockOperation) {
        while !operation.isCancelled {
            var handled = false
            autoreleasepool {
                do {
                    if let asset = try assetRepository.claimNextPendingCache(eventId: event.id) {
                        try processCache(asset: asset, event: event)
                        refreshProgress(eventId: event.id)
                        handled = true
                        return
                    }

                    if let asset = try assetRepository.claimNextCached(eventId: event.id) {
                        try processAnalysis(asset: asset, event: event)
                        refreshProgress(eventId: event.id)
                        handled = true
                        return
                    }
                } catch {
                    print("Worker error: \(error)")
                }
            }

            if handled {
                continue
            }

            Thread.sleep(forTimeInterval: 0.35)
        }
    }

    private func processCache(asset: Asset, event: Event) throws {
        let bookmarkData = currentBookmarkData(for: event)
        let resolved = try bookmarkStore.resolveBookmarkWithStaleFlag(bookmarkData)
        let folderURL = resolved.url

        if resolved.isStale {
            let refreshedBookmark = try bookmarkStore.withSecurityScopedAccess(url: folderURL) {
                try bookmarkStore.createFolderBookmark(url: folderURL)
            }
            try eventRepository.updateFolderBookmark(eventId: event.id, bookmark: refreshedBookmark)
            setBookmarkData(refreshedBookmark, for: event.id)
        }

        let cacheDir = try cacheImageGenerator.eventCacheDirectory(eventId: event.id)

        let result: Result<URL, Error> = try bookmarkStore.withSecurityScopedAccess(url: folderURL) {
            cacheImageGenerator.ensureCache(for: asset, eventFolderURL: folderURL, eventCacheDir: cacheDir)
        }

        switch result {
        case .success(let cacheURL):
            try assetRepository.markCached(assetId: asset.id, cacheRelativePath: cacheURL.lastPathComponent)
        case .failure(let error):
            try assetRepository.markFailed(assetId: asset.id, reason: error.localizedDescription)
        }
    }

    private func prepareEventForAnalysis(eventId: String) throws -> Event {
        guard var event = try eventRepository.fetchEvent(id: eventId) else {
            throw NSError(domain: "AnalysisQueue", code: 2, userInfo: [NSLocalizedDescriptionKey: "Event not found"])
        }

        let resolved = try bookmarkStore.resolveBookmarkWithStaleFlag(event.folderBookmark)
        if resolved.isStale {
            let refreshedBookmark = try bookmarkStore.withSecurityScopedAccess(url: resolved.url) {
                try bookmarkStore.createFolderBookmark(url: resolved.url)
            }
            try eventRepository.updateFolderBookmark(eventId: event.id, bookmark: refreshedBookmark)
            guard let updated = try eventRepository.fetchEvent(id: eventId) else {
                throw NSError(domain: "AnalysisQueue", code: 3, userInfo: [NSLocalizedDescriptionKey: "Event update failed"])
            }
            event = updated
            _ = try bookmarkStore.resolveBookmarkWithStaleFlag(event.folderBookmark)
        }

        return event
    }

    private func setFolderAccessError(eventId: String, message: String) {
        DispatchQueue.main.async {
            self.folderAccessErrorEventId = eventId
            self.folderAccessErrorMessage = message
        }
    }

    private func currentBookmarkData(for event: Event) -> Data {
        bookmarkStateQueue.sync {
            bookmarkDataByEventId[event.id] ?? event.folderBookmark
        }
    }

    private func setBookmarkData(_ bookmark: Data, for eventId: String) {
        bookmarkStateQueue.sync {
            bookmarkDataByEventId[eventId] = bookmark
        }
    }

    private func processAnalysis(asset: Asset, event: Event) throws {
        let clusterCache = try ensureClusterCache(eventId: event.id)
        let cacheDir = try cacheImageGenerator.eventCacheDirectory(eventId: event.id)
        guard let cacheRelativePath = asset.cacheRelativePath else {
            try assetRepository.markFailed(assetId: asset.id, reason: "Missing cache path")
            return
        }

        let cacheURL = cacheDir.appendingPathComponent(cacheRelativePath)
        guard FileManager.default.fileExists(atPath: cacheURL.path) else {
            try assetRepository.markFailed(assetId: asset.id, reason: "Cache file not found")
            return
        }

        let photo = try photoRepository.upsertPhoto(eventId: event.id, assetId: asset.id, takenAt: asset.takenAt)

        do {
            let detections = try visionFaceService.detectFacesAndEmbeddings(imageURL: cacheURL)
            let candidates = detections.map {
                FaceCandidate(boundingBox: $0.boundingBox, area: $0.area, embeddingData: $0.embedding, quality: $0.quality)
            }
            try clusteringEngine.assignFaces(
                eventId: event.id,
                photoId: photo.id,
                faces: candidates,
                clusterCache: clusterCache
            )
            try assetRepository.markDone(assetId: asset.id)
        } catch {
            try photoRepository.markFailed(photoId: photo.id)
            try assetRepository.markFailed(assetId: asset.id, reason: error.localizedDescription)
        }
    }

    private func initializeClusterCache(eventId: String) throws {
        let clusters = try clusterRepository.fetchClusters(eventId: eventId)
        setClusterCache(ClusterCache(clusters: clusters), eventId: eventId)
        print("Cluster cache loaded once for event \(eventId): \(clusters.count) clusters")
    }

    private func ensureClusterCache(eventId: String) throws -> ClusterCache {
        if let cache = clusterCache(eventId: eventId) {
            return cache
        }
        try initializeClusterCache(eventId: eventId)
        guard let cache = clusterCache(eventId: eventId) else {
            throw NSError(domain: "AnalysisQueue", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to initialize cluster cache"])
        }
        return cache
    }

    private func setClusterCache(_ cache: ClusterCache, eventId: String) {
        clusterCacheStateQueue.sync {
            clusterCacheByEventId[eventId] = cache
        }
    }

    private func clusterCache(eventId: String) -> ClusterCache? {
        clusterCacheStateQueue.sync {
            clusterCacheByEventId[eventId]
        }
    }

    private func removeClusterCache(eventId: String) {
        clusterCacheStateQueue.sync {
            clusterCacheByEventId.removeValue(forKey: eventId)
        }
    }

    private func startProgressRefresh(eventId: String) {
        let timer = DispatchSource.makeTimerSource(queue: refreshQueue)
        timer.schedule(deadline: .now() + .milliseconds(200), repeating: .seconds(1))
        timer.setEventHandler { [weak self] in
            self?.refreshProgress(eventId: eventId)
        }
        timer.resume()
        refreshTimer = timer
    }

    private func refreshProgress(eventId: String) {
        do {
            let counts = try assetRepository.statusCounts(eventId: eventId)
            let clusters = try clusterRepository.countClusters(eventId: eventId)
            let faces = try faceRepository.faceCount(eventId: eventId)
            let failed = try assetRepository.fetchFailed(eventId: eventId, limit: 200)

            DispatchQueue.main.async {
                self.progress = AnalysisProgress(
                    pendingCount: counts.pendingCache,
                    cachedCount: counts.cached,
                    analyzingCount: counts.analyzing,
                    analyzedCount: counts.done,
                    failedCount: counts.failed,
                    clusterCount: clusters,
                    faceCount: faces
                )
                self.failedAssets = failed
            }
        } catch {
            print("Failed to refresh progress: \(error)")
        }
    }
}
