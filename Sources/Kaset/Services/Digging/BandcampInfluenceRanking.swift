import Foundation

enum BandcampInfluenceRanking {
    static let releaseWindowDays = 365
    static let releasesPerPage = 6

    static func pickEntries(
        _ entries: [BandcampDiscographyEntry],
        now: Date,
        perPage: Int = Self.releasesPerPage
    ) -> [BandcampDiscographyEntry] {
        let newest = BandcampFollowParser.newest(entries, limit: entries.count)
        let cutoff = now.addingTimeInterval(-Double(Self.releaseWindowDays) * 86400)
        let recent = newest.filter { entry in
            entry.releaseDate.map { $0 >= cutoff } ?? false
        }
        if recent.isEmpty {
            return Array(newest.prefix(1))
        }
        return Array(recent.prefix(perPage))
    }

    static func ageInDays(_ date: Date?, now: Date, calendar: Calendar) -> Int? {
        guard let date else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day
    }

    static func matches(
        _ release: BandcampInfluenceRelease,
        filter: BandcampInfluenceFilter,
        isHeard: (BandcampInfluenceRelease) -> Bool,
        now: Date,
        calendar: Calendar,
        ignoringHeard: Bool = false
    ) -> Bool {
        let formats = release.details.formats
        switch filter.format {
        case .all:
            break
        case .vinyl:
            guard formats.contains(.vinyl) else { return false }
        case .cd:
            guard formats.contains(.cd) else { return false }
        case .cassette:
            guard formats.contains(.cassette) else { return false }
        case .digitalOnly:
            guard formats.isEmpty else { return false }
        }
        guard filter.source.accepts(isLabel: release.source.isLabel) else { return false }
        if let days = filter.period.days, !release.isUpcoming(now: now) {
            guard let age = Self.ageInDays(release.releaseDate, now: now, calendar: calendar), age <= days else {
                return false
            }
        }
        if let slug = filter.tagSlug, !release.details.tagSlugs.contains(slug) {
            return false
        }
        if filter.unheardOnly, !ignoringHeard, isHeard(release) {
            return false
        }
        return true
    }

    static func filter(
        _ releases: [BandcampInfluenceRelease],
        filter: BandcampInfluenceFilter,
        isHeard: (BandcampInfluenceRelease) -> Bool,
        now: Date,
        calendar: Calendar = .current
    ) -> [BandcampInfluenceRelease] {
        Self.sorted(
            releases.filter { Self.matches($0, filter: filter, isHeard: isHeard, now: now, calendar: calendar) },
            now: now
        )
    }

    static func sorted(_ releases: [BandcampInfluenceRelease], now: Date) -> [BandcampInfluenceRelease] {
        releases.sorted { lhs, rhs in
            let leftUpcoming = lhs.isUpcoming(now: now)
            let rightUpcoming = rhs.isUpcoming(now: now)
            if leftUpcoming != rightUpcoming {
                return leftUpcoming
            }
            switch (lhs.releaseDate, rhs.releaseDate) {
            case let (left?, right?) where left != right:
                return leftUpcoming ? left < right : left > right
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            default:
                return lhs.order < rhs.order
            }
        }
    }

    static func group(
        _ releases: [BandcampInfluenceRelease],
        now: Date,
        calendar: Calendar = .current
    ) -> [BandcampInfluenceGroupSection] {
        var buckets: [BandcampInfluenceGroup: [BandcampInfluenceRelease]] = [:]
        for release in releases {
            buckets[Self.group(of: release, now: now, calendar: calendar), default: []].append(release)
        }
        return BandcampInfluenceGroup.allCases.compactMap { group in
            guard let list = buckets[group], !list.isEmpty else { return nil }
            return BandcampInfluenceGroupSection(group: group, releases: list)
        }
    }

    static func group(of release: BandcampInfluenceRelease, now: Date, calendar: Calendar) -> BandcampInfluenceGroup {
        if release.isUpcoming(now: now) {
            return .preorders
        }
        guard let age = Self.ageInDays(release.releaseDate, now: now, calendar: calendar) else { return .older }
        switch age {
        case ..<7: return .thisWeek
        case ..<31: return .thisMonth
        case ..<92: return .lastThreeMonths
        case ..<365: return .thisYear
        default: return .older
        }
    }

    static func topTags(_ releases: [BandcampInfluenceRelease], limit: Int = 12) -> [BandcampTag] {
        var tally: [String: (tag: BandcampTag, count: Int, order: Int)] = [:]
        var order = 0
        for release in releases {
            for tag in release.details.tags {
                if let existing = tally[tag.slug] {
                    tally[tag.slug] = (existing.tag, existing.count + 1, existing.order)
                } else {
                    tally[tag.slug] = (tag, 1, order)
                    order += 1
                }
            }
        }
        return tally.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
            .prefix(max(limit, 0))
            .map(\.tag)
    }

    static func tagChips(
        _ releases: [BandcampInfluenceRelease],
        active: String?,
        fallback: [BandcampInfluenceRelease] = [],
        limit: Int = 12
    ) -> [BandcampTag] {
        let top = Self.topTags(releases, limit: limit)
        guard let active, !top.contains(where: { $0.slug == active }) else { return top }
        let known = (releases + fallback).lazy.flatMap(\.details.tags).first { $0.slug == active }
        return [known ?? BandcampTag(name: active, slug: active)] + top
    }

    static func mergeReleases(_ releases: [BandcampInfluenceRelease]) -> [BandcampInfluenceRelease] {
        var byKey: [String: BandcampInfluenceRelease] = [:]
        for release in releases {
            if let existing = byKey[release.id], existing.order <= release.order {
                continue
            }
            byKey[release.id] = release
        }
        return byKey.values.sorted { $0.order < $1.order }
    }

    static func labelCredits(_ releases: [BandcampInfluenceRelease]) -> [BandcampInfluenceLabelCredit] {
        var seen = Set<BandcampInfluenceLabelCredit>()
        var credits: [BandcampInfluenceLabelCredit] = []
        for release in releases where !release.source.isLabel {
            guard let labelID = release.details.labelID, labelID != release.source.bandID,
                  let labelName = release.details.labelName
            else { continue }
            let credit = BandcampInfluenceLabelCredit(labelID: labelID, labelName: labelName, artistName: release.source.name)
            if seen.insert(credit).inserted {
                credits.append(credit)
            }
        }
        return credits
    }

    static func score(_ evidence: [BandcampInfluenceEvidence]) -> Double {
        var recordSeeds = Set<String>()
        var releaseSeeds = Set<String>()
        var labels = Set<URL>()
        var artists = Set<String>()
        var maxSupporters = 0
        for item in evidence {
            switch item {
            case let .recommendedOn(seed, supporters):
                if seed.kind == .followedRelease {
                    releaseSeeds.insert(seed.key)
                } else {
                    recordSeeds.insert(seed.key)
                }
                maxSupporters = max(maxSupporters, supporters ?? 0)
            case let .onRoster(_, url):
                labels.insert(url)
            case let .releasesFollowedArtists(names):
                artists.formUnion(names)
            }
        }
        return 3 * Double(recordSeeds.count)
            + 1.5 * Double(releaseSeeds.count)
            + 2 * Double(labels.count)
            + 2 * Double(artists.count)
            + min(1, log10(1 + Double(maxSupporters)) / 2)
    }

    static func candidates(
        recommendations: [BandcampInfluenceSeedRecommendations],
        rosters: [BandcampInfluenceRoster],
        labelCredits: [BandcampInfluenceLabelCredit],
        excluded: Set<Int64>,
        limit: Int = 24
    ) -> [BandcampInfluenceCandidate] {
        var pool: [Int64: BandcampInfluenceCandidate] = [:]
        var order = 0

        func upsert(_ bandID: Int64, make: () -> BandcampInfluenceCandidate, update: (inout BandcampInfluenceCandidate) -> Void) {
            guard !excluded.contains(bandID) else { return }
            var candidate: BandcampInfluenceCandidate
            if let existing = pool[bandID] {
                candidate = existing
            } else {
                candidate = make()
                candidate.firstSeen = order
                order += 1
            }
            update(&candidate)
            pool[bandID] = candidate
        }

        for group in recommendations {
            for recommendation in group.recommendations {
                guard let artistID = recommendation.artistID.flatMap(Int64.init) else { continue }
                let host = recommendation.item.url.host()?.lowercased() ?? ""
                let artist = recommendation.item.artist ?? ""
                let isCompilation = artist.isEmpty || artist.lowercased().hasPrefix("various")
                let support = BandcampCatalogParser.supportersCount(recommendation.supportersText)
                upsert(artistID) {
                    BandcampInfluenceCandidate(
                        bandID: artistID,
                        name: isCompilation ? BandcampRecommendationsParser.prettySubdomain(host) : artist,
                        url: BandcampClient.bandRoot(of: recommendation.item.url),
                        imageURL: recommendation.item.artURL,
                        isLabel: isCompilation
                    )
                } update: { candidate in
                    if candidate.url == nil {
                        candidate.url = BandcampClient.bandRoot(of: recommendation.item.url)
                    }
                    if candidate.imageURL == nil {
                        candidate.imageURL = recommendation.item.artURL
                    }
                    if candidate.previewTrack == nil {
                        candidate.previewTrack = recommendation.previewTrack
                    }
                    let alreadyCounted = candidate.evidence.contains { evidence in
                        if case let .recommendedOn(seed, _) = evidence {
                            return seed.key == group.seed.key
                        }
                        return false
                    }
                    if !alreadyCounted {
                        candidate.evidence.append(.recommendedOn(seed: group.seed, supporterCount: support))
                    }
                }
            }
        }

        for roster in rosters {
            for artist in roster.artists {
                upsert(artist.bandID) {
                    BandcampInfluenceCandidate(
                        bandID: artist.bandID,
                        name: artist.name,
                        imageURL: artist.imageURL,
                        location: artist.location
                    )
                } update: { candidate in
                    if candidate.location == nil {
                        candidate.location = artist.location
                    }
                    let evidence = BandcampInfluenceEvidence.onRoster(labelName: roster.labelName, labelURL: roster.labelURL)
                    if !candidate.evidence.contains(evidence) {
                        candidate.evidence.append(evidence)
                    }
                }
            }
        }

        for credit in labelCredits {
            upsert(credit.labelID) {
                BandcampInfluenceCandidate(bandID: credit.labelID, name: credit.labelName, isLabel: true)
            } update: { candidate in
                if let index = candidate.evidence.firstIndex(where: { evidence in
                    if case .releasesFollowedArtists = evidence {
                        return true
                    }
                    return false
                }), case let .releasesFollowedArtists(names) = candidate.evidence[index] {
                    if !names.contains(credit.artistName) {
                        candidate.evidence[index] = .releasesFollowedArtists(artistNames: names + [credit.artistName])
                    }
                } else {
                    candidate.evidence.append(.releasesFollowedArtists(artistNames: [credit.artistName]))
                }
            }
        }

        return pool.values
            .map { candidate in
                var scored = candidate
                scored.score = Self.score(candidate.evidence)
                return scored
            }
            .filter { !$0.evidence.isEmpty }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.firstSeen < $1.firstSeen }
            .prefix(max(limit, 0))
            .map(\.self)
    }
}
