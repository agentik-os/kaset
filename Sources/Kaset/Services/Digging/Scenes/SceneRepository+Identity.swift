import Foundation

extension SceneRepository {
    func resolve(_ ref: SceneArtistRef, force: Bool = false) async -> SceneArtist {
        let key = ref.key
        var artist = await self.store.artist(key) ?? SceneArtist(ref: ref, resolvedAt: .distantPast)
        artist.mbid = artist.mbid ?? ref.mbid
        artist.raID = artist.raID ?? ref.raID
        artist.raSlug = artist.raSlug ?? ref.raSlug
        artist.discogsID = artist.discogsID ?? ref.discogsID
        artist.bandcampURL = artist.bandcampURL ?? ref.bandcampURL
        if !force, await self.store.isFresh(artist.resolvedAt, ttl: SceneTTL.musicBrainz) {
            return artist
        }
        let sources = self.sources
        if sources.contains(.musicBrainz) {
            artist = await self.resolveMusicBrainz(artist)
        }
        if sources.contains(.residentAdvisor) {
            artist = await self.resolveResidentAdvisor(artist)
        }
        if sources.contains(.discogs), let token = await self.discogsToken() {
            artist = await self.resolveDiscogs(artist, token: token)
        }
        artist.resolvedAt = self.now()
        await self.store.upsert(artist)
        return await self.store.artist(key) ?? artist
    }

    func resolveMusicBrainz(_ input: SceneArtist) async -> SceneArtist {
        var artist = input
        if let pinned = await self.store.pinnedID(artist.id, source: .musicBrainz) {
            artist.mbid = pinned
        }
        if artist.mbid == nil, let bandcamp = artist.bandcampURL,
           let linked = try? await self.musicBrainz.artists(linkedTo: bandcamp),
           let match = linked.first(where: { SceneIdentity.sameName($0.name, artist.name) })
        {
            artist.mbid = match.mbid
            artist.confidence = .linked
        }
        if artist.mbid == nil, let candidates = try? await self.musicBrainz.searchArtists(name: artist.name) {
            let decision = SceneIdentityResolver.decideMusicBrainz(
                seedName: artist.name,
                candidates: candidates,
                knownCountryCode: artist.countryCode
            )
            switch decision.decision {
            case let .accept(confidence):
                artist.mbid = decision.candidate?.mbid
                artist.confidence = max(artist.confidence, confidence)
            case .ambiguous:
                for candidate in candidates where SceneIdentity.sameName(candidate.name, artist.name) {
                    guard await !self.store.isRejected(artist.id, source: .musicBrainz, externalID: candidate.mbid) else { continue }
                    Self.addCandidate(&artist, SceneArtistCandidate(
                        source: .musicBrainz,
                        externalID: candidate.mbid,
                        name: candidate.name,
                        detail: [candidate.disambiguation, candidate.countryCode].compactMap(\.self).joined(separator: " · "),
                        url: URL(string: "https://musicbrainz.org/artist/\(candidate.mbid)")
                    ))
                }
            case .reject:
                break
            }
        }
        guard let mbid = artist.mbid, let detail = try? await self.musicBrainz.artist(mbid: mbid) else { return artist }
        artist.countryCode = artist.countryCode ?? detail.countryCode
        artist.raSlug = artist.raSlug ?? detail.raSlug
        artist.discogsID = artist.discogsID ?? detail.discogsID
        artist.bandcampURL = artist.bandcampURL ?? detail.bandcampURL
        Self.addLink(&artist, "MusicBrainz", URL(string: "https://musicbrainz.org/artist/\(mbid)"))
        Self.addLink(&artist, "Songkick", detail.songkickURL)
        for name in detail.personNames {
            Self.addAlias(&artist, SceneAlias(name: name, kind: .realName, source: .musicBrainz))
        }
        for name in detail.aliases {
            Self.addAlias(&artist, SceneAlias(name: name, kind: .alias, source: .musicBrainz))
        }
        for name in detail.groups {
            Self.addAlias(&artist, SceneAlias(name: name, kind: .group, source: .musicBrainz))
        }
        for name in detail.members {
            Self.addAlias(&artist, SceneAlias(name: name, kind: .member, source: .musicBrainz))
        }
        return artist
    }

    func resolveResidentAdvisor(_ input: SceneArtist) async -> SceneArtist {
        var artist = input
        if let pinned = await self.store.pinnedID(artist.id, source: .residentAdvisor) {
            artist.raSlug = pinned
        }
        let linkedSlugs = Set([artist.raSlug].compactMap(\.self))
        if artist.raSlug == nil, let hits = try? await self.residentAdvisor.search(terms: [artist.name])[artist.name] {
            let slugs = hits.filter { $0.type == "ARTIST" && SceneIdentity.sameName($0.value, artist.name) }.compactMap(\.slug)
            let found = await (try? self.residentAdvisor.artistEvents(slugs: Array(slugs.prefix(3)), kind: .upcoming)) ?? [:]
            for slug in slugs.prefix(3) {
                guard let result = found[slug] else { continue }
                let decision = SceneIdentityResolver.decideResidentAdvisor(
                    seedName: artist.name,
                    candidate: SceneRACandidate(name: result.artist.name, bandcamp: result.artist.bandcamp, slug: slug),
                    knownBandcamp: artist.bandcampURL,
                    linkedSlugs: linkedSlugs
                )
                if case let .accept(confidence) = decision {
                    artist.raSlug = slug
                    artist.confidence = max(artist.confidence, confidence)
                    await self.store.upsert(Self.attach(result.events, to: result.artist.ref))
                    break
                }
                if decision == .ambiguous, await !self.store.isRejected(artist.id, source: .residentAdvisor, externalID: slug) {
                    Self.addCandidate(&artist, SceneArtistCandidate(
                        source: .residentAdvisor,
                        externalID: slug,
                        name: result.artist.name,
                        detail: result.artist.countryCode,
                        url: result.artist.pageURL
                    ))
                }
            }
        }
        guard let slug = artist.raSlug, let profile = try? await self.residentAdvisor.profile(slug: slug) else { return artist }
        artist.raID = profile.artist.id
        artist.imageURL = profile.artist.imageURL ?? artist.imageURL
        artist.countryCode = artist.countryCode ?? profile.artist.countryCode
        if artist.bandcampURL == nil, let bandcamp = profile.artist.bandcamp.flatMap(URL.init(string:)) {
            artist.bandcampURL = BandcampClient.bandRoot(of: bandcamp)
        }
        if artist.discogsID == nil {
            artist.discogsID = profile.artist.discogs.flatMap(SceneIdentityResolver.discogsArtistID(fromURL:))
        }
        artist.related = profile.related
        for label in profile.labels where !artist.labels.contains(where: { SceneIdentity.sameName($0.name, label.name) }) {
            artist.labels.append(label)
        }
        for alias in profile.artist.aliases {
            Self.addAlias(&artist, SceneAlias(name: alias, kind: .alias, source: .residentAdvisor))
        }
        Self.addLink(&artist, String(localized: "Resident Advisor"), profile.artist.pageURL)
        artist.candidates.removeAll { $0.source == .residentAdvisor }
        return artist
    }

    func resolveDiscogs(_ input: SceneArtist, token: String) async -> SceneArtist {
        var artist = input
        if let pinned = await self.store.pinnedID(artist.id, source: .discogs).flatMap(Int.init) {
            artist.discogsID = pinned
        }
        if artist.discogsID == nil, let hits = try? await self.discogs.sceneSearch(artist.name, type: "artist", token: token) {
            for hit in hits.prefix(2) where SceneIdentity.sameName(hit.title, artist.name) {
                guard let candidate = try? await self.discogsArtist(hit.id, token: token) else { continue }
                let decision = SceneIdentityResolver.decideDiscogs(
                    seedName: artist.name,
                    artistName: candidate.name,
                    artistURLs: candidate.urls,
                    knownBandcamp: artist.bandcampURL,
                    nameVariations: candidate.nameVariations
                )
                if case let .accept(confidence) = decision {
                    artist.discogsID = candidate.id
                    artist.confidence = max(artist.confidence, confidence)
                    break
                }
                if decision == .ambiguous, await !self.store.isRejected(artist.id, source: .discogs, externalID: "\(candidate.id)") {
                    Self.addCandidate(&artist, SceneArtistCandidate(
                        source: .discogs,
                        externalID: "\(candidate.id)",
                        name: candidate.name,
                        detail: candidate.realName,
                        url: candidate.pageURL
                    ))
                }
            }
        }
        guard let id = artist.discogsID, let detail = try? await self.discogsArtist(id, token: token) else { return artist }
        Self.addLink(&artist, "Discogs", detail.pageURL)
        if let real = detail.realName {
            Self.addAlias(&artist, SceneAlias(name: real, kind: .realName, source: .discogs))
        }
        for alias in detail.aliases {
            Self.addAlias(&artist, SceneAlias(name: alias.name, kind: .alias, source: .discogs))
        }
        for group in detail.groups {
            Self.addAlias(&artist, SceneAlias(name: group.name, kind: .group, source: .discogs))
        }
        for member in detail.members {
            Self.addAlias(&artist, SceneAlias(name: member.name, kind: .member, source: .discogs))
        }
        if artist.bandcampURL == nil,
           let bandcamp = detail.urls.compactMap(URL.init(string:)).first(where: { $0.host()?.hasSuffix(".bandcamp.com") == true })
        {
            artist.bandcampURL = BandcampClient.bandRoot(of: bandcamp)
        }
        if let releases = try? await self.discogsArtistReleases(id, token: token) {
            for label in Self.topLabels(in: releases, limit: 10) where !artist.labels.contains(where: { SceneIdentity.sameName($0.name, label) }) {
                artist.labels.append(SceneLabelRef(name: label))
            }
        }
        return artist
    }

    static func topLabels(in releases: [DiscogsSceneRelease], limit: Int) -> [String] {
        var counts: [String: Int] = [:]
        for release in releases where release.role == nil || release.role == "Main" {
            for label in release.labels where !DiscogsSceneParser.isVarious(label) {
                counts[label, default: 0] += 1
            }
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }

    func discogsArtist(_ id: Int, token: String) async throws -> DiscogsSceneArtist? {
        if let cached = await self.store.discogsArtist(id) {
            return cached
        }
        guard let artist = try await self.discogs.sceneArtist(id: id, token: token) else { return nil }
        await self.store.setDiscogsArtist(artist)
        return artist
    }

    func discogsArtistReleases(_ id: Int, token: String) async throws -> [DiscogsSceneRelease] {
        if let cached = await self.store.discogsArtistReleases(id) {
            return cached
        }
        let releases = try await self.discogs.sceneArtistReleases(id: id, token: token)
        await self.store.setDiscogsArtistReleases(id, releases)
        return releases
    }

    func discogsReleaseLabels(of name: String, discogsID: Int? = nil, token: String, cachedOnly: Bool = false) async -> [String] {
        if let discogsID {
            let releases = cachedOnly
                ? await self.store.discogsArtistReleases(discogsID)
                : await (try? self.discogsArtistReleases(discogsID, token: token))
            return (releases ?? []).filter { $0.role == nil || $0.role == "Main" }.compactMap(\.labels.first)
        }
        let key = SceneIdentity.key(for: name)
        var hits = await self.store.discogsReleaseSearch(key)
        if hits == nil, !cachedOnly, let fetched = try? await self.discogs.sceneReleases(byArtist: name, token: token) {
            await self.store.setDiscogsReleaseSearch(key, fetched)
            hits = fetched
        }
        return Self.exactArtistLabels(hits ?? [], name: name)
    }

    static let minimumExactReleaseHits = 2

    static func exactArtistLabels(_ hits: [DiscogsSceneSearchHit], name: String) -> [String] {
        let exact = hits.filter { Self.isExactArtistHit($0, name: name) }
        guard exact.count >= Self.minimumExactReleaseHits else { return [] }
        return exact.compactMap(\.labels.first)
    }

    static func isExactArtistHit(_ hit: DiscogsSceneSearchHit, name: String) -> Bool {
        guard let range = hit.title.range(of: " - ") else { return false }
        let credit = hit.title[..<range.lowerBound].replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
        guard credit.range(of: #"\(\d+\)$"#, options: .regularExpression) == nil else { return false }
        return SceneIdentity.sameName(credit, name)
    }
}
