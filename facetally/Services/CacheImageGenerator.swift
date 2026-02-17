import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

final class CacheImageGenerator {
    enum CacheError: LocalizedError {
        case sourceUnreadable
        case decodeFailed
        case rawDecodeFailed
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .sourceUnreadable:
                return "Source image cannot be opened"
            case .decodeFailed:
                return "Failed to decode image for cache"
            case .rawDecodeFailed:
                return "RAW decode is not supported for this file"
            case .writeFailed:
                return "Failed to write cache image"
            }
        }
    }

    private let maxPixel: Int
    private let jpegQuality: Double
    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    init(maxPixel: Int = 1600, jpegQuality: Double = 0.75) {
        self.maxPixel = maxPixel
        self.jpegQuality = jpegQuality
    }

    func ensureCache(for asset: Asset, eventFolderURL: URL, eventCacheDir: URL) -> Result<URL, Error> {
        do {
            try FileManager.default.createDirectory(at: eventCacheDir, withIntermediateDirectories: true)
            let cacheURL = eventCacheDir.appendingPathComponent("\(asset.cacheKey).jpg")
            if FileManager.default.fileExists(atPath: cacheURL.path) {
                return .success(cacheURL)
            }

            let sourceURL = eventFolderURL.appendingPathComponent(asset.relativePath)
            guard FileManager.default.fileExists(atPath: sourceURL.path) else {
                return .failure(CacheError.sourceUnreadable)
            }

            guard let image = decodeForCache(sourceURL: sourceURL, fileType: asset.fileType) else {
                return .failure(asset.fileType == "raw" ? CacheError.rawDecodeFailed : CacheError.decodeFailed)
            }

            try writeJPEG(image: image, destinationURL: cacheURL)
            return .success(cacheURL)
        } catch {
            return .failure(error)
        }
    }

    func eventCacheDirectory(eventId: String) throws -> URL {
        let appSupport = try AppDatabase.applicationSupportDirectory()
        let cacheRoot = appSupport.appendingPathComponent("EventCaches", isDirectory: true)
        return cacheRoot.appendingPathComponent(eventId, isDirectory: true)
    }

    func removeEventCacheDirectory(eventId: String) throws {
        let dir = try eventCacheDirectory(eventId: eventId)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    private func decodeForCache(sourceURL: URL, fileType: String) -> CGImage? {
        if let image = decodeWithImageIO(sourceURL: sourceURL) {
            return image
        }

        if fileType == "raw" {
            return decodeRawWithCIRAWFilter(sourceURL: sourceURL)
        }

        return nil
    }

    private func decodeWithImageIO(sourceURL: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceShouldCache: false
        ]

        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func decodeRawWithCIRAWFilter(sourceURL: URL) -> CGImage? {
        guard let rawFilter = CIRAWFilter(imageURL: sourceURL) else {
            return nil
        }

        guard var output = rawFilter.outputImage else {
            return nil
        }

        if let orientation = exifOrientation(sourceURL: sourceURL), orientation > 0 {
            output = output.oriented(forExifOrientation: Int32(orientation))
        }

        let extent = output.extent
        guard !extent.isEmpty else {
            return nil
        }

        let longestEdge = max(extent.width, extent.height)
        let scale = min(1.0, CGFloat(maxPixel) / longestEdge)
        let resized = scale < 1
            ? output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : output

        return ciContext.createCGImage(resized, from: resized.extent)
    }

    private func exifOrientation(sourceURL: URL) -> Int? {
        guard
            let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return nil
        }
        return properties[kCGImagePropertyOrientation] as? Int
    }

    private func writeJPEG(image: CGImage, destinationURL: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(destinationURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CacheError.writeFailed
        }

        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: jpegQuality
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        if !CGImageDestinationFinalize(destination) {
            throw CacheError.writeFailed
        }
    }
}
