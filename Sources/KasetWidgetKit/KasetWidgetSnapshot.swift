import Foundation

public struct KasetWidgetSnapshot: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable {
        case music
        case video
        case bandcamp
    }

    public var source: Source
    public var title: String
    public var subtitle: String?
    public var isPlaying: Bool
    public var isLiked: Bool
    public var isSubscribed: Bool?
    public var canSubscribe: Bool
    public var volume: Double
    public var artworkURL: String?
    public var queueLabel: String?
    public var updatedAt: Date

    public init(
        source: Source,
        title: String,
        subtitle: String?,
        isPlaying: Bool,
        isLiked: Bool,
        isSubscribed: Bool?,
        canSubscribe: Bool,
        volume: Double,
        artworkURL: String?,
        queueLabel: String?,
        updatedAt: Date = Date()
    ) {
        self.source = source
        self.title = title
        self.subtitle = subtitle
        self.isPlaying = isPlaying
        self.isLiked = isLiked
        self.isSubscribed = isSubscribed
        self.canSubscribe = canSubscribe
        self.volume = volume
        self.artworkURL = artworkURL
        self.queueLabel = queueLabel
        self.updatedAt = updatedAt
    }

    public func isSameContent(as other: KasetWidgetSnapshot) -> Bool {
        var lhs = self
        var rhs = other
        lhs.updatedAt = .distantPast
        rhs.updatedAt = .distantPast
        return lhs == rhs
    }
}

public enum KasetWidgetStore {
    public static let widgetKind = "KasetNowPlayingWidget"
    public static let directoryName = "Kaset Widget"
    public static let snapshotFileName = "now-playing.json"
    public static let artworkFileName = "artwork.jpg"

    public static var directory: URL {
        let home = Self.realHomeDirectory()
        return home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(Self.directoryName, isDirectory: true)
    }

    public static var snapshotURL: URL {
        Self.directory.appendingPathComponent(Self.snapshotFileName)
    }

    public static var artworkURL: URL {
        Self.directory.appendingPathComponent(Self.artworkFileName)
    }

    public static func readSnapshot() -> KasetWidgetSnapshot? {
        guard let data = try? Data(contentsOf: Self.snapshotURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(KasetWidgetSnapshot.self, from: data)
    }

    public static func write(_ snapshot: KasetWidgetSnapshot?) throws {
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        guard let snapshot else {
            try? FileManager.default.removeItem(at: Self.snapshotURL)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(snapshot).write(to: Self.snapshotURL, options: .atomic)
    }

    public static func writeArtwork(_ data: Data?) throws {
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        guard let data else {
            try? FileManager.default.removeItem(at: Self.artworkURL)
            return
        }
        try data.write(to: Self.artworkURL, options: .atomic)
    }

    public static func realHomeDirectory() -> URL {
        if let entry = getpwuid(getuid()), let path = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }
}
