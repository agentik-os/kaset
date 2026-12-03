import Foundation

public struct AIDiggerVeto: Codable, Sendable, Hashable {
    public enum Scope: String, Codable, Sendable, CaseIterable {
        case target
        case artist
    }

    public var scope: Scope
    public var value: String
    public var vetoedAt: Date

    public init(scope: Scope, value: String, vetoedAt: Date) {
        self.scope = scope
        self.value = value
        self.vetoedAt = vetoedAt
    }
}

public struct AIDiggerVetoList: Codable, Sendable, Equatable {
    public static let defaultCapacity = 2000

    public private(set) var entries: [AIDiggerVeto]
    public var capacity: Int

    public init(entries: [AIDiggerVeto] = [], capacity: Int = Self.defaultCapacity) {
        self.entries = entries
        self.capacity = capacity
    }

    private enum CodingKeys: String, CodingKey {
        case entries
        case capacity
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.entries = try container.decodeIfPresent([AIDiggerVeto].self, forKey: .entries) ?? []
        self.capacity = try container.decodeIfPresent(Int.self, forKey: .capacity) ?? Self.defaultCapacity
    }

    public var count: Int {
        self.entries.count
    }

    public mutating func veto(target: String, at date: Date) {
        self.insert(AIDiggerVeto(scope: .target, value: target.trimmingCharacters(in: .whitespacesAndNewlines), vetoedAt: date))
    }

    public mutating func veto(artist: String, at date: Date) {
        self.insert(AIDiggerVeto(scope: .artist, value: AIDiggerBlocklist.normalize(artist), vetoedAt: date))
    }

    public func isVetoed(target: String) -> Bool {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return self.entries.contains { $0.scope == .target && $0.value == trimmed }
    }

    public func vetoedArtist(in subject: AIDiggerSubject) -> String? {
        let artists = self.entries.filter { $0.scope == .artist }.map(\.value)
        guard !artists.isEmpty else { return nil }
        let matcher = AIDiggerBlocklist(artists: artists, tags: [])
        for credit in subject.artists + [subject.title].compactMap(\.self) {
            if let artist = matcher.blockedArtist(in: credit) {
                return artist
            }
        }
        return nil
    }

    public func vetoes(_ request: AIDiggerActionRequest) -> Bool {
        self.isVetoed(target: request.target) || self.vetoedArtist(in: request.subject) != nil
    }

    private mutating func insert(_ veto: AIDiggerVeto) {
        guard !veto.value.isEmpty else { return }
        self.entries.removeAll { $0.scope == veto.scope && $0.value == veto.value }
        self.entries.append(veto)
        let overflow = self.entries.count - max(self.capacity, 0)
        if overflow > 0 {
            self.entries.removeFirst(overflow)
        }
    }
}
