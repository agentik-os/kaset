import Foundation

enum SceneProximityEngine {
    static let clubNightMaxArtists = 12
    static let minimumAppearances = 3.0
    static let topCount = 12
    static let omnipresencePercentile = 0.95

    static func sizeFactor(_ size: Int) -> Double {
        1 / (1 + log(Double(max(1, size - 1))))
    }

    static func contexts(from event: SceneEvent) -> [SceneContext] {
        let lineup = event.lineup.filter { !SceneIdentity.key(for: $0.displayName).isEmpty }
        guard lineup.count >= 2 else { return [] }
        let size = max(event.size, lineup.count)
        let keys = lineup.map { SceneIdentity.key(for: $0.displayName) }
        let source = event.primarySource ?? .musicBrainz
        let sourceURL = event.sources.first?.url
        let groupKey = Self.independenceKey(for: event)
        var contexts: [SceneContext] = []

        let refsByKey = Dictionary(
            lineup.map { (SceneIdentity.key(for: $0.displayName), $0.artist ?? SceneArtistRef(name: $0.displayName)) },
            uniquingKeysWith: { first, _ in first }
        )

        func add(_ kind: SceneContextKind, members: Set<String>, size: Int, suffix: String, independence: String? = nil) {
            guard members.count >= 2 else { return }
            contexts.append(SceneContext(
                id: "\(event.id)#\(kind.rawValue)#\(suffix)",
                kind: kind,
                members: members,
                refs: members.sorted().compactMap { refsByKey[$0] },
                size: size,
                independenceKey: independence ?? groupKey,
                day: event.day,
                title: event.parentTitle ?? event.title,
                place: event.venue?.placeLine,
                source: source,
                sourceURL: sourceURL,
                eventID: event.id
            ))
        }

        var groups: [Int: Set<String>] = [:]
        for (index, slot) in lineup.enumerated() {
            if let group = slot.b2bGroup {
                groups[group, default: []].insert(keys[index])
            }
        }
        for (group, members) in groups.sorted(by: { $0.key < $1.key }) {
            add(.b2b, members: members, size: members.count, suffix: "\(group)")
        }

        let staged = Dictionary(grouping: lineup.indices.filter { lineup[$0].stage != nil }) { lineup[$0].stage ?? "" }
        if !staged.isEmpty {
            for (stage, indices) in staged.sorted(by: { $0.key < $1.key }) {
                let members = Set(indices.map { keys[$0] })
                add(event.isFestival ? .festivalStageDay : .sameRoomNight, members: members, size: indices.count, suffix: stage)
                let timed = indices.filter { lineup[$0].start != nil }.sorted { (lineup[$0].start ?? "") < (lineup[$1].start ?? "") }
                for (left, right) in zip(timed, timed.dropFirst()) where keys[left] != keys[right] {
                    add(.adjacentSlot, members: [keys[left], keys[right]], size: 2, suffix: "\(stage)#\(left)")
                }
            }
            let unstaged = lineup.indices.filter { lineup[$0].stage == nil }
            if event.isFestival, !unstaged.isEmpty {
                add(.festivalEdition, members: Set(keys), size: size, suffix: "all")
            }
        } else if event.isFestival {
            add(.festivalEdition, members: Set(keys), size: size, suffix: "all")
        } else {
            add(.clubNight, members: Set(keys), size: size, suffix: "all")
        }
        return contexts
    }

    static func labelContexts(labels: [SceneLabelRef: [SceneArtistRef]], source: SceneSource = .discogs) -> [SceneContext] {
        labels.sorted { $0.key.key < $1.key.key }.compactMap { label, artists in
            let members = Set(artists.map(\.key))
            guard members.count >= 2 else { return nil }
            return SceneContext(
                id: "label#\(label.key)",
                kind: .sharedLabel,
                members: members,
                refs: artists,
                size: min(members.count, 200),
                independenceKey: "label:\(label.key)",
                day: nil,
                title: label.name,
                place: nil,
                source: source,
                sourceURL: label.discogsID.flatMap { URL(string: "https://www.discogs.com/label/\($0)") },
                eventID: nil
            )
        }
    }

    static func relatedContexts(subject: SceneArtistRef, related: [SceneArtistRef], source: SceneSource, url: URL?) -> [SceneContext] {
        related.map { other in
            SceneContext(
                id: "related#\(subject.key)#\(other.key)",
                kind: .sourceRelated,
                members: [subject.key, other.key],
                refs: [subject, other],
                size: 2,
                independenceKey: "related:\(source.rawValue):\(subject.key)",
                day: nil,
                title: source.displayName,
                place: nil,
                source: source,
                sourceURL: url,
                eventID: nil
            )
        }
    }

    static func independenceKey(for event: SceneEvent) -> String {
        if event.isFestival {
            let series = event.promoters.first?.id ?? Self.seriesName(event.parentTitle ?? event.title)
            return "festival:\(series):\(event.day?.year ?? 0)"
        }
        if let promoter = event.promoters.first {
            return "promoter:\(promoter.id)"
        }
        if let venue = event.venue {
            return "venue:\(venue.key):\(event.day?.monthKey ?? "")"
        }
        return "event:\(event.id)"
    }

    static func seriesName(_ title: String) -> String {
        let base = title.components(separatedBy: ":").first ?? title
        let stripped = base.replacingOccurrences(of: #"\b(19|20)\d{2}\b.*$"#, with: "", options: .regularExpression)
        return SceneIdentity.normalize(stripped)
    }

    static func appearanceCounts(_ contexts: [SceneContext]) -> [String: Int] {
        var groups: [String: Set<String>] = [:]
        for context in contexts where context.kind.countsAsIndependent {
            for member in context.members {
                groups[member, default: []].insert(context.independenceKey)
            }
        }
        return groups.mapValues(\.count)
    }

    static func rank(
        seeds: [SceneArtistRef],
        candidates: [SceneArtistRef]? = nil,
        contexts: [SceneContext],
        hideOmnipresent: Bool,
        limit: Int = SceneProximityEngine.topCount
    ) -> [SceneProximity] {
        let seedKeys = Set(seeds.map(\.key))
        guard !seedKeys.isEmpty else { return [] }
        let appearances = Self.appearanceCounts(contexts)
        var refs: [String: SceneArtistRef] = [:]
        for context in contexts {
            for ref in context.refs where refs[ref.key] == nil {
                refs[ref.key] = ref
            }
        }
        for ref in candidates ?? [] {
            refs[ref.key] = refs[ref.key].map { ref.merged(with: $0) } ?? ref
        }
        let allowed = candidates.map { Set($0.map(\.key)) }
        var perCandidate: [String: [String: SceneContextHit]] = [:]
        var related: [String: [SceneContextHit]] = [:]
        var seedNamesByCandidate: [String: Set<String>] = [:]
        let seedNames = Dictionary(seeds.map { ($0.key, $0.name) }, uniquingKeysWith: { first, _ in first })
        for context in contexts {
            let touchingSeeds = context.members.intersection(seedKeys)
            guard !touchingSeeds.isEmpty else { continue }
            for member in context.members where !seedKeys.contains(member) {
                if let allowed, !allowed.contains(member) {
                    continue
                }
                let hit = SceneContextHit(context: context, weight: context.weight)
                seedNamesByCandidate[member, default: []].formUnion(touchingSeeds.compactMap { seedNames[$0] })
                if context.kind.countsAsIndependent {
                    if let existing = perCandidate[member]?[context.independenceKey], existing.weight >= hit.weight {
                        continue
                    }
                    perCandidate[member, default: [:]][context.independenceKey] = hit
                } else {
                    related[member, default: []].append(hit)
                }
            }
        }
        let seedAppearances = max(Self.minimumAppearances, Double(seedKeys.map { appearances[$0] ?? 0 }.max() ?? 0))
        var results: [SceneProximity] = []
        let candidateKeys = Set(perCandidate.keys).union(related.keys)
        for key in candidateKeys {
            let hits = Array((perCandidate[key] ?? [:]).values)
            let relatedHits = related[key] ?? []
            let independent = hits.count(where: { $0.weight > 0 })
            let strongest = hits.map(\.context.kind.baseWeight).max() ?? 0
            guard independent >= 2 || strongest >= 0.8 else { continue }
            let candidateAppearances = max(Self.minimumAppearances, Double(appearances[key] ?? 0))
            let raw = hits.reduce(0) { $0 + $1.weight } + (relatedHits.map(\.weight).max() ?? 0)
            let score = raw / sqrt(seedAppearances * candidateAppearances)
            let ordered = (hits + relatedHits).sorted { lhs, rhs in
                lhs.weight != rhs.weight ? lhs.weight > rhs.weight : (lhs.context.day ?? SceneDay(year: 0, month: 1, day: 1)) > (rhs.context.day ?? SceneDay(year: 0, month: 1, day: 1))
            }
            let ref = refs[key] ?? SceneArtistRef(name: key)
            results.append(SceneProximity(
                candidate: ref,
                score: score,
                independentContexts: independent,
                topContexts: Array(ordered.prefix(3)),
                latestDay: hits.compactMap(\.context.day).max(),
                seedNames: (seedNamesByCandidate[key] ?? []).sorted()
            ))
        }
        if hideOmnipresent {
            results = Self.removingOmnipresent(results, appearances: appearances)
        }
        return Array(results.sorted { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            let left = lhs.latestDay ?? SceneDay(year: 0, month: 1, day: 1)
            let right = rhs.latestDay ?? SceneDay(year: 0, month: 1, day: 1)
            return left != right ? left > right : lhs.candidate.name < rhs.candidate.name
        }.prefix(limit))
    }

    static func removingOmnipresent(_ results: [SceneProximity], appearances: [String: Int]) -> [SceneProximity] {
        let counts = results.map { appearances[$0.candidate.key] ?? 0 }.sorted()
        guard counts.count >= 2 else { return results }
        let index = Int((Double(counts.count - 1) * Self.omnipresencePercentile).rounded(.down))
        let threshold = counts[index]
        return results.filter { proximity in
            let count = appearances[proximity.candidate.key] ?? 0
            let festivalOnly = proximity.topContexts.allSatisfy(\.context.kind.isFestivalOnly)
            return !(count > threshold && festivalOnly)
        }
    }

    static func reason(for proximity: SceneProximity) -> String {
        let parts = proximity.topContexts.map { Self.reason(for: $0, seeds: proximity.seedNames) }
        return parts.joined(separator: " · ")
    }

    static func reason(for hit: SceneContextHit, seeds: [String]) -> String {
        let context = hit.context
        let who = seeds.first ?? ""
        let when = context.day.map(Self.format) ?? ""
        let source = context.source.displayName
        switch context.kind {
        case .b2b:
            return String(localized: "B2B with \(who) at \(context.title), \(when) (\(source))")
        case .adjacentSlot:
            return String(localized: "Plays right before or after \(who) at \(context.title), \(when) (\(source))")
        case .sameRoomNight:
            return String(localized: "Same room as \(who) at \(context.title), \(when) (\(source))")
        case .labelShowcase, .sharedLabel:
            return String(localized: "Both on \(context.title) (\(source))")
        case .clubNight:
            return String(localized: "Same night as \(who) at \(context.title), \(when) (\(source))")
        case .festivalStageDay:
            return String(localized: "Same stage as \(who) at \(context.title), \(when) (\(source))")
        case .festivalEdition:
            return String(localized: "Same festival as \(who): \(context.title), \(when) (\(source))")
        case .sourceRelated:
            return String(localized: "\(source) lists as related")
        }
    }

    static func format(_ day: SceneDay) -> String {
        guard let date = day.date(in: SceneEventMerger.calendar) else { return day.isoString }
        return date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale.current))
    }

    static func lineupSuggestions(
        event: SceneEvent,
        seeds: [SceneArtistRef],
        contexts: [SceneContext],
        hideOmnipresent: Bool
    ) -> (ranked: [SceneProximity], alsoOnLineup: [SceneArtistRef]) {
        let lineupRefs = event.lineup.map { $0.artist ?? SceneArtistRef(name: $0.displayName) }
        let lineupKeys = Set(lineupRefs.map(\.key))
        let presentSeeds = seeds.filter { lineupKeys.contains($0.key) }
        guard !presentSeeds.isEmpty else { return ([], []) }
        let seedKeys = Set(presentSeeds.map(\.key))
        let candidates = event.lineup.compactMap(\.artist).filter { !seedKeys.contains($0.key) }
        let currentContexts = Self.contexts(from: event)
        let otherContexts = contexts.filter { $0.eventID != event.id }
        let ranked = Self.rank(
            seeds: presentSeeds,
            candidates: candidates,
            contexts: otherContexts + currentContexts,
            hideOmnipresent: hideOmnipresent,
            limit: candidates.count
        ).filter { proximity in
            proximity.topContexts.contains { $0.context.eventID != event.id }
                || proximity.topContexts.contains { $0.context.kind.baseWeight >= 0.8 }
        }
        let rankedKeys = Set(ranked.map(\.candidate.key))
        var seen = Set<String>()
        let also = candidates.filter { !rankedKeys.contains($0.key) && seen.insert($0.key).inserted }
        return (ranked, also)
    }
}
