import Foundation

struct SceneSeedCandidate: Sendable {
    let name: String
    let origin: SceneSeedOrigin
    var bandcampURL: URL?
    var bandcampBandID: Int64?
    var plays = 1
}

enum SceneSeedRanker {
    static let maxSeeds = 60
    static let minimumHistoryPlays = 2

    static func seeds(from candidates: [SceneSeedCandidate], enabled: Set<SceneSeedOrigin>) -> [SceneSeed] {
        var historyPlays: [String: Int] = [:]
        for candidate in candidates where candidate.origin == .ytmHistory {
            historyPlays[SceneIdentity.key(for: candidate.name), default: 0] += candidate.plays
        }
        var best: [String: SceneSeed] = [:]
        for candidate in candidates where enabled.contains(candidate.origin) {
            let key = SceneIdentity.key(for: candidate.name)
            guard !key.isEmpty, !DiscogsSceneParser.isVarious(candidate.name) else { continue }
            var weight = candidate.origin.weight
            var plays: Int?
            if candidate.origin == .ytmHistory {
                let count = historyPlays[key] ?? 0
                guard count >= Self.minimumHistoryPlays else { continue }
                weight = 0.5 + 0.1 * Double(min(count, 5))
                plays = count
            }
            let seed = SceneSeed(
                artist: SceneArtistRef(name: candidate.name, bandcampURL: candidate.bandcampURL),
                origin: candidate.origin,
                weight: weight,
                bandcampBandID: candidate.bandcampBandID,
                plays: plays
            )
            if let existing = best[key] {
                var merged = existing.weight >= seed.weight ? existing : seed
                merged.artist = merged.artist.merged(with: existing.artist.merged(with: seed.artist))
                merged.bandcampBandID = existing.bandcampBandID ?? seed.bandcampBandID
                best[key] = merged
            } else {
                best[key] = seed
            }
        }
        return Array(best.values.sorted { lhs, rhs in
            lhs.weight != rhs.weight ? lhs.weight > rhs.weight : lhs.artist.name < rhs.artist.name
        }.prefix(Self.maxSeeds))
    }
}

@MainActor
enum SceneSeedCollector {
    static let bandcampLimit = 200

    static func collect(
        enabled: Set<SceneSeedOrigin>,
        musicClient: (any YTMusicClientProtocol)?,
        youtubeClient: (any YouTubeClientProtocol)?
    ) async -> [SceneSeed] {
        var candidates: [SceneSeedCandidate] = []
        candidates += Self.memoryCandidates()
        if let fan = BandcampAccount.shared.fan {
            candidates += await Self.bandcampCandidates(fanID: fan.id, enabled: enabled)
        }
        if let musicClient {
            candidates += await Self.musicCandidates(client: musicClient, enabled: enabled)
        }
        if let youtubeClient, enabled.contains(.ytSubscriptions),
           let channels = try? await youtubeClient.getSubscribedChannels()
        {
            candidates += channels.prefix(Self.bandcampLimit).compactMap { channel in
                Self.artistName(fromChannel: channel.name).map { SceneSeedCandidate(name: $0, origin: .ytSubscriptions) }
            }
        }
        return SceneSeedRanker.seeds(from: candidates, enabled: enabled)
    }

    nonisolated static func artistName(fromChannel name: String) -> String? {
        guard let range = name.range(of: #"\s+-\s+Topic$"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let artist = name[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        return artist.isEmpty ? nil : artist
    }

    static func memoryCandidates() -> [SceneSeedCandidate] {
        DiggingMemoryStore.shared.finds.compactMap { find in
            let name: String? = switch find.subject.kind {
            case .artist: find.subject.title
            default: find.subject.artist
            }
            guard let name, !name.isEmpty else { return nil }
            let bandcamp = find.subject.kind == .artist ? find.subject.ids.bandcampAlbumURL ?? find.subject.ids.bandcampTrackURL : nil
            return SceneSeedCandidate(
                name: name,
                origin: .diggingMemory,
                bandcampURL: bandcamp.map(BandcampClient.bandRoot)
            )
        }
    }

    private static func bandcampCandidates(fanID: Int64, enabled: Set<SceneSeedOrigin>) async -> [SceneSeedCandidate] {
        var candidates: [SceneSeedCandidate] = []
        let client = BandcampClient.shared
        if enabled.contains(.bandcampFollowing), let items = try? await client.allItems(.following, fanID: fanID, limit: Self.bandcampLimit) {
            candidates += items.map { item in
                SceneSeedCandidate(
                    name: item.title,
                    origin: .bandcampFollowing,
                    bandcampURL: BandcampClient.bandRoot(of: item.url),
                    bandcampBandID: item.tralbumKey.flatMap { Int64($0.dropFirst()) }
                )
            }
        }
        for (kind, origin) in [(BandcampLibraryKind.collection, SceneSeedOrigin.bandcampPurchases), (.wishlist, .bandcampWishlist)]
            where enabled.contains(origin)
        {
            guard let page = try? await client.library(kind, fanID: fanID, count: Self.bandcampLimit) else { continue }
            candidates += page.items.compactMap { item in
                guard let artist = item.artist, !artist.isEmpty else { return nil }
                return SceneSeedCandidate(name: artist, origin: origin, bandcampURL: BandcampClient.bandRoot(of: item.url))
            }
        }
        return candidates
    }

    private static func musicCandidates(client: any YTMusicClientProtocol, enabled: Set<SceneSeedOrigin>) async -> [SceneSeedCandidate] {
        var candidates: [SceneSeedCandidate] = []
        if enabled.contains(.ytmLibrary), let content = try? await client.getLibraryContent() {
            candidates += content.artists.map { SceneSeedCandidate(name: $0.name, origin: .ytmLibrary) }
        }
        if enabled.contains(.ytmHistory), let history = try? await client.getHistory() {
            for section in history.sections {
                for item in section.items {
                    guard case let .song(song) = item else { continue }
                    for artist in song.artists.prefix(2) where !artist.name.isEmpty {
                        candidates.append(SceneSeedCandidate(name: artist.name, origin: .ytmHistory))
                    }
                }
            }
        }
        return candidates
    }
}
