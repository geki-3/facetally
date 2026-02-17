import Foundation
import SwiftUI
import Combine

@MainActor
final class DIContainer: ObservableObject {
    let database: AppDatabase

    let eventRepository: EventRepository
    let assetRepository: AssetRepository
    let photoRepository: PhotoRepository
    let faceRepository: FaceRepository
    let clusterRepository: ClusterRepository

    let bookmarkStore: BookmarkStore
    let metadataReader: ImageMetadataReader
    let settingsStore: SettingsStore
    let folderScanner: FolderScanner
    let cacheImageGenerator: CacheImageGenerator
    let visionFaceService: VisionFaceService
    let clusteringEngine: ClusteringEngine
    let statsService: StatsService
    let analysisQueue: AnalysisQueue

    @Published var selectedEventId: String?

    init() {
        do {
            database = try AppDatabase()
        } catch {
            fatalError("Failed to open database: \(error)")
        }

        eventRepository = EventRepository(database: database)
        assetRepository = AssetRepository(database: database)
        photoRepository = PhotoRepository(database: database)
        faceRepository = FaceRepository(database: database)
        clusterRepository = ClusterRepository(database: database)

        bookmarkStore = BookmarkStore()
        metadataReader = ImageMetadataReader()
        settingsStore = SettingsStore()
        folderScanner = FolderScanner(assetRepository: assetRepository, metadataReader: metadataReader)
        cacheImageGenerator = CacheImageGenerator()
        visionFaceService = VisionFaceService()
        clusteringEngine = ClusteringEngine(
            faceRepository: faceRepository,
            clusterRepository: clusterRepository,
            photoRepository: photoRepository,
            visionFaceService: visionFaceService,
            settingsStore: settingsStore,
            thresholdAssign: 0.32,
            thresholdSuggest: 0.42,
            repCount: 5
        )
        statsService = StatsService(clusterRepository: clusterRepository)
        analysisQueue = AnalysisQueue(
            eventRepository: eventRepository,
            assetRepository: assetRepository,
            photoRepository: photoRepository,
            faceRepository: faceRepository,
            clusterRepository: clusterRepository,
            bookmarkStore: bookmarkStore,
            cacheImageGenerator: cacheImageGenerator,
            visionFaceService: visionFaceService,
            clusteringEngine: clusteringEngine
        )

        if let first = try? eventRepository.fetchEvents().first {
            selectedEventId = first.id
        }
    }

    func deleteEvent(_ event: Event) {
        do {
            try eventRepository.deleteEvent(id: event.id)
            try cacheImageGenerator.removeEventCacheDirectory(eventId: event.id)
            if selectedEventId == event.id {
                selectedEventId = try eventRepository.fetchEvents().first?.id
            }
        } catch {
            print("Failed to delete event: \(error)")
        }
    }
}
