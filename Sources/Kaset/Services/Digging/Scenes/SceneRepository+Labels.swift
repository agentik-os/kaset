import Foundation

extension SceneRepository {
    func labelPage(_ input: SceneLabelRef) async -> SceneLabelPage {
        var label = input
        await self.store.noteRecent(label)
        var discogsLabel: DiscogsSceneLabel?
        var releases: [DiscogsSceneRelease] = []
        if let token = await self.discogsToken() {
            if label.discogsID == nil {
                label.discogsID = await self.resolveDiscogsLabel(label, token: token)
            }
            if let id = label.discogsID {
                discogsLabel = await self.discogsLabel(id, token: token)
                releases = await self.discogsLabelReleases(id, token: token)
                if label.bandcampURL == nil {
                    label.bandcampURL = discogsLabel?.bandcampURL
                }
            }
        }
        let roster = Self.roster(from: releases, excluding: label.name)
        let showcases = await SceneSimilarityEngine.labelShowcases(label: label.name, events: self.store.allEvents(), today: self.today)
        return SceneLabelPage(label: label, discogs: discogsLabel, releases: releases, roster: roster, showcases: showcases)
    }

    static func roster(from releases: [DiscogsSceneRelease], excluding labelName: String) -> [SceneLabelRosterEntry] {
        var counts: [String: SceneLabelRosterEntry] = [:]
        for release in releases {
            for name in release.creditedArtists where !SceneIdentity.sameName(name, labelName) {
                let key = SceneIdentity.key(for: name)
                let entry = counts[key] ?? SceneLabelRosterEntry(name: name, releases: 0, latestYear: nil)
                counts[key] = SceneLabelRosterEntry(
                    name: entry.name,
                    releases: entry.releases + 1,
                    latestYear: [entry.latestYear, release.year].compactMap(\.self).max()
                )
            }
        }
        return counts.values
            .sorted { lhs, rhs in
                lhs.releases != rhs.releases ? lhs.releases > rhs.releases : (lhs.latestYear ?? 0) > (rhs.latestYear ?? 0)
            }
    }

    func resolveDiscogsLabel(_ label: SceneLabelRef, token: String) async -> Int? {
        if let linked = await self.store.discogsLabelLink(label.key) {
            return linked
        }
        guard let hits = try? await self.discogs.sceneSearch(label.name, type: "label", token: token) else { return nil }
        let exact = hits.filter { SceneIdentity.sameName(DiscogsSceneParser.cleanName($0.title), label.name) }
        var chosen: Int?
        if let bandcamp = label.bandcampURL {
            for hit in exact.prefix(3) {
                guard let detail = await self.discogsLabel(hit.id, token: token) else { continue }
                if detail.bandcampURL.map({ SceneIdentityResolver.normalizedURL($0.absoluteString) })
                    == SceneIdentityResolver.normalizedURL(BandcampClient.bandRoot(of: bandcamp).absoluteString)
                {
                    chosen = hit.id
                    break
                }
            }
        }
        if chosen == nil, exact.count == 1 {
            chosen = exact.first?.id
        }
        if let chosen {
            await self.store.setDiscogsLabelLink(label.key, id: chosen)
        }
        return chosen
    }

    func discogsLabel(_ id: Int, token: String) async -> DiscogsSceneLabel? {
        if let cached = await self.store.discogsLabel(id) {
            return cached
        }
        guard let label = try? await self.discogs.sceneLabel(id: id, token: token) else { return nil }
        await self.store.setDiscogsLabel(label)
        return label
    }

    func discogsLabelReleases(_ id: Int, token: String) async -> [DiscogsSceneRelease] {
        if let cached = await self.store.discogsLabelReleases(id) {
            return cached
        }
        guard let releases = try? await self.discogs.sceneLabelReleases(id: id, token: token) else { return [] }
        await self.store.setDiscogsLabelReleases(id, releases)
        return releases
    }

    func similar(
        subjectName: String,
        isLabel: Bool,
        artist: SceneArtist?,
        recommendations: [BandcampSimilarSeller],
        roster: [String],
        subjectURL: URL? = nil
    ) async -> SceneSimilarResult {
        var input = SceneSimilarInput(subjectName: subjectName, subjectIsLabel: isLabel, recommendations: recommendations, roster: roster)
        let token = await self.discogsToken()
        if isLabel {
            var rosterNames = roster
            if let token {
                let page = await self.labelPage(SceneLabelRef(name: subjectName, bandcampURL: subjectURL ?? artist?.bandcampURL))
                rosterNames += page.roster.prefix(12).map(\.name)
                var seen = Set<String>()
                rosterNames = rosterNames.filter { seen.insert(SceneIdentity.key(for: $0)).inserted }
                input.roster = rosterNames
                for name in rosterNames.prefix(Self.rosterLookupBudget) {
                    let labels = await self.discogsReleaseLabels(of: name, token: token)
                    input.rosterLabels[name] = labels.filter { !SceneIdentity.sameName($0, subjectName) }
                }
            }
        } else if let artist {
            if let token, let id = artist.discogsID {
                input.subjectReleases = await (try? self.discogsArtistReleases(id, token: token)) ?? []
                for label in Self.topLabels(in: input.subjectReleases, limit: Self.labelmateLabelBudget) {
                    guard let labelID = await self.resolveDiscogsLabel(SceneLabelRef(name: label), token: token) else { continue }
                    let releases = await self.discogsLabelReleases(labelID, token: token)
                    input.labelmates[label] = Self.roster(from: releases, excluding: label).prefix(15).map(\.name)
                }
            }
            input.proximities = await self.closeInScene(artist)
            input.related = artist.related
        }
        var result = SceneSimilarityEngine.similar(input)
        if !isLabel, let token {
            for item in result.artists.prefix(Self.rosterLookupBudget) {
                input.neighbourLabels[item.name] = await self.discogsReleaseLabels(of: item.name, token: token)
            }
            result = SceneSimilarityEngine.similar(input)
        }
        return await self.attachUpcoming(result)
    }

    func attachUpcoming(_ result: SceneSimilarResult) async -> SceneSimilarResult {
        var result = result
        let today = self.today
        let events = await self.store.allEvents()
        var fetched = 0
        for index in result.artists.indices {
            let item = result.artists[index]
            let key = SceneIdentity.key(for: item.name)
            if let url = item.bandcampURL, fetched < Self.similarShowBudget, self.sources.contains(.bandcamp) {
                let mark = await self.store.fetchMark(key, source: .bandcamp)
                if await !self.store.isFresh(mark?.fetchedAt, ttl: SceneTTL.bandcampShows) {
                    fetched += 1
                    if let shows = await self.bandcampShows(for: item.artistRef, url: url, bandID: nil) {
                        await self.store.upsert(shows)
                        await self.store.mark(key, source: .bandcamp, upcoming: shows.map(\.id), past: [])
                    }
                }
            }
            let upcoming = await self.store.events(featuring: key).filter { $0.isUpcoming(today: today) }
            result.artists[index].upcoming = SceneEventMerger.dedupe(upcoming).sorted { ($0.day ?? today) < ($1.day ?? today) }
        }
        for index in result.labels.indices {
            result.labels[index].upcoming = SceneSimilarityEngine.labelShowcases(label: result.labels[index].name, events: events, today: today)
        }
        return result
    }
}
