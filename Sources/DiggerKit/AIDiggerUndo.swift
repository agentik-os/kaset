import Foundation

public enum AIDiggerUndoInverse: String, Codable, Sendable, CaseIterable {
    case unlikeTrack = "unlike_track"
    case removeFromWishlist = "remove_from_wishlist"
    case unfollow
    case removeTrackFromPlaylist = "remove_track_from_playlist"
    case removeAgentCreatedPlaylist = "remove_agent_created_playlist"

    public init?(undoing kind: AIDiggerActionKind) {
        switch kind {
        case .ytmLike, .ytLikeVideo: self = .unlikeTrack
        case .bandcampWishlistAdd: self = .removeFromWishlist
        case .bandcampFollow, .ytmSubscribeArtist: self = .unfollow
        case .ytmPlaylistAdd: self = .removeTrackFromPlaylist
        case .ytmPlaylistCreate: self = .removeAgentCreatedPlaylist
        default: return nil
        }
    }

    public var vetoesArtist: Bool {
        self == .unfollow
    }
}

public struct AIDiggerUndoEntry: Codable, Sendable, Hashable, Identifiable {
    public static let defaultLifetime: TimeInterval = 7 * 24 * 3600

    public var id: UUID
    public var kind: AIDiggerActionKind
    public var target: String
    public var playlistID: String?
    public var subject: AIDiggerSubject
    public var executedAt: Date
    public var inverse: AIDiggerUndoInverse
    public var expiresAt: Date
    public var undone: Bool

    public init?(
        id: UUID = UUID(),
        request: AIDiggerActionRequest,
        executedAt: Date,
        lifetime: TimeInterval = Self.defaultLifetime
    ) {
        guard let inverse = AIDiggerUndoInverse(undoing: request.kind) else { return nil }
        self.id = id
        self.kind = request.kind
        self.target = request.trimmedTarget
        self.playlistID = request.trimmedPlaylistID
        self.subject = request.subject
        self.executedAt = executedAt
        self.inverse = inverse
        self.expiresAt = executedAt.addingTimeInterval(lifetime)
        self.undone = false
    }

    public func isExpired(at date: Date) -> Bool {
        date >= self.expiresAt
    }

    public func isPending(at date: Date) -> Bool {
        !self.undone && !self.isExpired(at: date)
    }
}

public struct AIDiggerUndoStack: Codable, Sendable, Equatable {
    public static let defaultCapacity = 200

    public private(set) var entries: [AIDiggerUndoEntry]
    public var capacity: Int

    public init(entries: [AIDiggerUndoEntry] = [], capacity: Int = Self.defaultCapacity) {
        self.entries = entries
        self.capacity = capacity
    }

    private enum CodingKeys: String, CodingKey {
        case entries
        case capacity
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.entries = try container.decodeIfPresent([AIDiggerUndoEntry].self, forKey: .entries) ?? []
        self.capacity = try container.decodeIfPresent(Int.self, forKey: .capacity) ?? Self.defaultCapacity
    }

    public var count: Int {
        self.entries.count
    }

    @discardableResult
    public mutating func push(
        _ request: AIDiggerActionRequest,
        at date: Date,
        lifetime: TimeInterval = AIDiggerUndoEntry.defaultLifetime
    ) -> AIDiggerUndoEntry? {
        guard let entry = AIDiggerUndoEntry(request: request, executedAt: date, lifetime: lifetime) else { return nil }
        self.push(entry)
        return entry
    }

    public mutating func push(_ entry: AIDiggerUndoEntry) {
        self.entries.append(entry)
        let overflow = self.entries.count - max(self.capacity, 0)
        if overflow > 0 {
            self.entries.removeFirst(overflow)
        }
    }

    public func pending(at date: Date) -> [AIDiggerUndoEntry] {
        self.entries.filter { $0.isPending(at: date) }
    }

    public func entry(id: UUID) -> AIDiggerUndoEntry? {
        self.entries.first { $0.id == id }
    }

    @discardableResult
    public mutating func markUndone(_ id: UUID, at date: Date) -> AIDiggerUndoEntry? {
        guard let index = self.entries.firstIndex(where: { $0.id == id }),
              self.entries[index].isPending(at: date)
        else { return nil }
        self.entries[index].undone = true
        return self.entries[index]
    }

    public mutating func prune(at date: Date) {
        self.entries.removeAll { $0.isExpired(at: date) }
    }
}
