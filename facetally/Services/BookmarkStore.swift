import Foundation

final class BookmarkStore {
    enum BookmarkError: LocalizedError {
        case cannotAccessSecurityScopedResource

        var errorDescription: String? {
            switch self {
            case .cannotAccessSecurityScopedResource:
                return "Failed to start security-scoped access."
            }
        }
    }

    func createFolderBookmark(url: URL) throws -> Data {
        try url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    func resolveBookmarkWithStaleFlag(_ data: Data) throws -> (url: URL, isStale: Bool) {
        var isStale = false
        let resolvedURL = try URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        return (resolvedURL, isStale)
    }

    func resolveBookmark(_ data: Data) throws -> URL {
        try resolveBookmarkWithStaleFlag(data).url
    }

    func withSecurityScopedAccess<T>(url: URL, _ block: () throws -> T) throws -> T {
        // iOSでもUIDocumentPicker由来の外部フォルダURLアクセス時にはstart/stopの対が必要。
        let didStart = url.startAccessingSecurityScopedResource()
        guard didStart else {
            throw BookmarkError.cannotAccessSecurityScopedResource
        }

        defer {
            url.stopAccessingSecurityScopedResource()
        }
        return try block()
    }
}
