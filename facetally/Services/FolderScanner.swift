import CryptoKit
import Foundation

final class FolderScanner {
    private let assetRepository: AssetRepository
    private let metadataReader: ImageMetadataReader

    private let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "heic", "heif", "png",
        "dng", "cr2", "cr3", "nef", "arw", "raf", "rw2", "orf"
    ]

    init(assetRepository: AssetRepository, metadataReader: ImageMetadataReader) {
        self.assetRepository = assetRepository
        self.metadataReader = metadataReader
    }

    @discardableResult
    func scan(eventId: String, folderURL: URL) throws -> [Asset] {
        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var scannedAssets: [Asset] = []

        for case let fileURL as URL in enumerator {
            let `extension` = fileURL.pathExtension.lowercased()
            guard supportedExtensions.contains(`extension`) else {
                continue
            }

            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
            guard values.isRegularFile == true else {
                continue
            }

            let fileSize = Int64(values.fileSize ?? 0)
            let mtime = values.contentModificationDate ?? Date.distantPast
            let relativePath = relativePath(base: folderURL, fileURL: fileURL)
            let fileType = Self.fileType(for: `extension`)
            let cacheKey = Self.makeCacheKey(relativePath: relativePath, fileSize: fileSize, modifiedAt: mtime)
            let metadata = metadataReader.readMetadata(fileURL: fileURL)

            let asset = Asset(
                id: Self.makeAssetId(eventId: eventId, relativePath: relativePath),
                eventId: eventId,
                relativePath: relativePath,
                fileSize: fileSize,
                fileMTime: mtime,
                fileType: fileType,
                cacheKey: cacheKey,
                cacheRelativePath: nil,
                status: .pendingCache,
                errorMessage: nil,
                takenAt: metadata.takenAt,
                width: metadata.width,
                height: metadata.height
            )

            try assetRepository.upsertScannedAsset(asset)
            let latest = try assetRepository.fetchAsset(id: asset.id) ?? asset
            scannedAssets.append(latest)
        }

        return scannedAssets.sorted { $0.relativePath < $1.relativePath }
    }

    private func relativePath(base: URL, fileURL: URL) -> String {
        let basePath = base.path.hasSuffix("/") ? base.path : base.path + "/"
        let absolute = fileURL.path
        if absolute.hasPrefix(basePath) {
            return String(absolute.dropFirst(basePath.count))
        }
        return fileURL.lastPathComponent
    }

    static func fileType(for ext: String) -> String {
        switch ext {
        case "jpg", "jpeg":
            return "jpeg"
        case "heic", "heif":
            return "heic"
        case "png":
            return "png"
        case "dng", "cr2", "cr3", "nef", "arw", "raf", "rw2", "orf":
            return "raw"
        default:
            return ext
        }
    }

    static func makeAssetId(eventId: String, relativePath: String) -> String {
        let input = "\(eventId)|\(relativePath)"
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func makeCacheKey(relativePath: String, fileSize: Int64, modifiedAt: Date) -> String {
        let input = "\(relativePath)|\(fileSize)|\(modifiedAt.timeIntervalSince1970)"
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
