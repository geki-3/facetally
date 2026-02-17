import Foundation
import ImageIO

final class ImageMetadataReader {
    func readMetadata(fileURL: URL) -> (takenAt: Date?, width: Int?, height: Int?, orientation: Int?) {
        guard
            let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
            let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return (nil, nil, nil, nil)
        }

        let width = metadata[kCGImagePropertyPixelWidth] as? Int
        let height = metadata[kCGImagePropertyPixelHeight] as? Int
        let orientation = metadata[kCGImagePropertyOrientation] as? Int

        var takenAt: Date?
        if let exif = metadata[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let dateString = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            takenAt = parseExifDate(dateString)
        }

        if takenAt == nil,
           let tiff = metadata[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let dateString = tiff[kCGImagePropertyTIFFDateTime] as? String {
            takenAt = parseExifDate(dateString)
        }

        return (takenAt, width, height, orientation)
    }

    private func parseExifDate(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: raw)
    }
}
