import Foundation

enum SceneLineupBuilder {
    static func edition(for event: SceneEvent, lookup: [String: SceneEvent]) -> SceneFestivalEdition {
        let children = event.childIDs.compactMap { lookup[$0] }
        guard !children.isEmpty else {
            return SceneFestivalEdition(event: event, days: [Self.day(title: event.title, day: event.day, slots: event.lineup)])
        }
        var days: [SceneFestivalDay] = []
        let stageChildren = children.filter { $0.stageName != nil }
        let dayChildren = children.filter { $0.stageName == nil }
        for dayEvent in dayChildren {
            let stages = dayEvent.childIDs.compactMap { lookup[$0] }.filter { $0.stageName != nil }
            if stages.isEmpty {
                days.append(Self.day(title: Self.dayTitle(dayEvent, parent: event), day: dayEvent.day, slots: dayEvent.lineup))
            } else {
                days.append(SceneFestivalDay(
                    title: Self.dayTitle(dayEvent, parent: event),
                    day: dayEvent.day,
                    stages: stages.sorted { $0.title < $1.title }.map { SceneStage(name: $0.stageName ?? $0.title, slots: Self.timed($0.lineup)) }
                ))
            }
        }
        let byDay = Dictionary(grouping: stageChildren) { $0.day }
        for (day, stages) in byDay.sorted(by: { ($0.key ?? SceneDay(year: 0, month: 1, day: 1)) < ($1.key ?? SceneDay(year: 0, month: 1, day: 1)) }) {
            if let index = days.firstIndex(where: { $0.day == day && day != nil }) {
                let existing = days[index]
                let merged = existing.stages + stages.map { SceneStage(name: $0.stageName ?? $0.title, slots: Self.timed($0.lineup)) }
                days[index] = SceneFestivalDay(title: existing.title, day: existing.day, stages: merged)
            } else {
                days.append(SceneFestivalDay(
                    title: day.map(SceneProximityEngine.format) ?? event.title,
                    day: day,
                    stages: stages.sorted { $0.title < $1.title }.map { SceneStage(name: $0.stageName ?? $0.title, slots: Self.timed($0.lineup)) }
                ))
            }
        }
        if !event.lineup.isEmpty, days.allSatisfy({ $0.stages.allSatisfy(\.slots.isEmpty) }) {
            days.append(Self.day(title: event.title, day: event.day, slots: event.lineup))
        }
        return SceneFestivalEdition(
            event: event,
            days: days.sorted { ($0.day ?? SceneDay(year: 9999, month: 1, day: 1), $0.title) < ($1.day ?? SceneDay(year: 9999, month: 1, day: 1), $1.title) }
        )
    }

    static func day(title: String, day: SceneDay?, slots: [SceneSlot]) -> SceneFestivalDay {
        let lineupTitle = String(localized: "Lineup")
        let grouped = Dictionary(grouping: slots) { $0.stage ?? "" }
        let order = slots.reduce(into: [String]()) { result, slot in
            let name = slot.stage ?? ""
            if !result.contains(name) {
                result.append(name)
            }
        }
        let stages = order.map { name in
            SceneStage(name: name.isEmpty ? lineupTitle : name, slots: Self.timed(grouped[name] ?? []))
        }
        return SceneFestivalDay(title: title, day: day, stages: stages)
    }

    static func timed(_ slots: [SceneSlot]) -> [SceneSlot] {
        guard slots.contains(where: { $0.start != nil }) else { return slots }
        return slots.sorted { lhs, rhs in
            let left = Self.sortableTime(lhs.start)
            let right = Self.sortableTime(rhs.start)
            return left != right ? left < right : lhs.order < rhs.order
        }
    }

    static func sortableTime(_ time: String?) -> String {
        guard let time, let hour = Int(time.prefix(2)) else { return "99:99" }
        let shifted = hour < 8 ? hour + 24 : hour
        return String(format: "%02d", shifted) + time.dropFirst(2)
    }

    private static func dayTitle(_ day: SceneEvent, parent: SceneEvent) -> String {
        if day.title.hasPrefix(parent.title) {
            let rest = day.title.dropFirst(parent.title.count).trimmingCharacters(in: CharacterSet(charactersIn: ",: ").union(.whitespaces))
            if !rest.isEmpty {
                return rest
            }
        }
        return day.day.map(SceneProximityEngine.format) ?? day.title
    }
}

struct NextNightsPlan: Sendable {
    let nights: [SceneNightMatch]
    let festivals: [SceneNightMatch]
}

struct NextNightsQuery: Sendable {
    var places: [SceneHomePlace]
    var scope: SceneScope
    var radiusKm: Double
    var today: SceneDay
    var horizonDays: Int
    var cityListingIDs: Set<String> = []
}

enum NextNightsPlanner {
    static let cityListingBonus = 0.3
    static let smallNightBonus = 0.2

    static func matches(events: [SceneEvent], seeds: [SceneSeed], query: NextNightsQuery) -> NextNightsPlan {
        let calendar = SceneEventMerger.calendar
        let today = query.today
        let seedsByKey = Dictionary(seeds.map { ($0.artist.key, $0) }, uniquingKeysWith: { lhs, rhs in lhs.weight >= rhs.weight ? lhs : rhs })
        var nights: [SceneNightMatch] = []
        var festivals: [SceneNightMatch] = []
        for event in SceneEventMerger.dedupe(events) {
            guard let day = event.day, let offset = day.days(from: today, calendar: calendar),
                  offset >= 0 || (event.endDay.map { $0 >= today } ?? false),
                  offset <= query.horizonDays
            else { continue }
            guard Self.isInScope(event, places: query.places, scope: query.scope, radiusKm: query.radiusKm) else { continue }
            let matched = event.lineupKeys.compactMap { seedsByKey[$0] }.sorted { $0.weight > $1.weight }
            guard !matched.isEmpty else { continue }
            let fromListing = query.cityListingIDs.contains(event.id)
            var score = matched.reduce(0) { $0 + $1.weight }
            if fromListing, matched.count >= 2 {
                score += Self.cityListingBonus
            }
            if !event.isFestival, event.size > 0, event.size <= SceneProximityEngine.clubNightMaxArtists {
                score += Self.smallNightBonus
            }
            let match = SceneNightMatch(event: event, seeds: matched, score: score, fromCityListing: fromListing)
            if event.isFestival {
                festivals.append(match)
            } else {
                nights.append(match)
            }
        }
        let order: (SceneNightMatch, SceneNightMatch) -> Bool = { lhs, rhs in
            let left = lhs.event.day ?? today
            let right = rhs.event.day ?? today
            if left != right {
                return left < right
            }
            return lhs.score != rhs.score ? lhs.score > rhs.score : lhs.event.id < rhs.event.id
        }
        return NextNightsPlan(nights: nights.sorted(by: order), festivals: festivals.sorted(by: order))
    }

    static func isInScope(_ event: SceneEvent, places: [SceneHomePlace], scope: SceneScope, radiusKm: Double) -> Bool {
        guard scope != .anywhere, !places.isEmpty else { return true }
        guard let venue = event.venue else { return false }
        switch scope {
        case .anywhere:
            return true
        case .myCountries:
            guard let code = venue.countryCode else { return false }
            return places.contains { $0.countryCode?.uppercased() == code.uppercased() }
        case .myCities:
            let city = venue.city.map(SceneIdentity.normalize) ?? ""
            for place in places {
                if !city.isEmpty, SceneIdentity.normalize(place.name) == city {
                    return true
                }
                if let lat = place.latitude, let lon = place.longitude, let vLat = venue.latitude, let vLon = venue.longitude,
                   SceneGeo.distanceKm(lat1: lat, lon1: lon, lat2: vLat, lon2: vLon) <= radiusKm
                {
                    return true
                }
            }
            return false
        }
    }

    static func weekBucket(_ day: SceneDay?, today: SceneDay, calendar: Calendar = SceneEventMerger.calendar) -> Int {
        guard let day, let offset = day.days(from: today, calendar: calendar) else { return 1 }
        return offset < 7 ? 0 : 1
    }
}
