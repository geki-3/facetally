import Foundation

enum Migrations {
    static let all: [String] = [
        """
        CREATE TABLE IF NOT EXISTS Event (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            createdAt REAL NOT NULL,
            folderBookmark BLOB NOT NULL,
            folderDisplayPath TEXT NOT NULL
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS Asset (
            id TEXT PRIMARY KEY,
            eventId TEXT NOT NULL,
            relativePath TEXT NOT NULL,
            fileSize INTEGER NOT NULL,
            fileMTime REAL NOT NULL,
            fileType TEXT NOT NULL,
            cacheKey TEXT NOT NULL,
            cacheRelativePath TEXT,
            status TEXT NOT NULL,
            errorMessage TEXT,
            takenAt REAL,
            width INTEGER,
            height INTEGER,
            FOREIGN KEY(eventId) REFERENCES Event(id) ON DELETE CASCADE,
            UNIQUE(eventId, relativePath)
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS Photo (
            id TEXT PRIMARY KEY,
            eventId TEXT NOT NULL,
            assetId TEXT NOT NULL,
            takenAt REAL,
            analysisStatus TEXT NOT NULL,
            faceCount INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY(eventId) REFERENCES Event(id) ON DELETE CASCADE,
            FOREIGN KEY(assetId) REFERENCES Asset(id) ON DELETE CASCADE,
            UNIQUE(eventId, assetId)
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS PersonCluster (
            id TEXT PRIMARY KEY,
            eventId TEXT NOT NULL,
            displayName TEXT,
            coverFaceId TEXT,
            centroidEmbeddingData BLOB NOT NULL,
            repEmbeddingsData BLOB NOT NULL,
            photoCount INTEGER NOT NULL DEFAULT 0,
            faceCount INTEGER NOT NULL DEFAULT 0,
            lastSeenAt REAL,
            FOREIGN KEY(eventId) REFERENCES Event(id) ON DELETE CASCADE
        );
        """,
        """
        CREATE TABLE IF NOT EXISTS Face (
            id TEXT PRIMARY KEY,
            eventId TEXT NOT NULL,
            photoId TEXT NOT NULL,
            boundingBoxX REAL NOT NULL,
            boundingBoxY REAL NOT NULL,
            boundingBoxW REAL NOT NULL,
            boundingBoxH REAL NOT NULL,
            faceArea REAL NOT NULL,
            quality REAL NOT NULL,
            embeddingData BLOB NOT NULL,
            clusterId TEXT NOT NULL,
            FOREIGN KEY(eventId) REFERENCES Event(id) ON DELETE CASCADE,
            FOREIGN KEY(photoId) REFERENCES Photo(id) ON DELETE CASCADE,
            FOREIGN KEY(clusterId) REFERENCES PersonCluster(id) ON DELETE CASCADE
        );
        """,
        "CREATE INDEX IF NOT EXISTS idx_asset_event_status ON Asset(eventId, status);",
        "CREATE INDEX IF NOT EXISTS idx_face_event_cluster ON Face(eventId, clusterId);",
        "CREATE INDEX IF NOT EXISTS idx_cluster_event_photo_count ON PersonCluster(eventId, photoCount);"
    ]
}
