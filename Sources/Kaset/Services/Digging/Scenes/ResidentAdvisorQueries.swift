import Foundation

enum ResidentAdvisorQueries {
    static let maxBatch = 10

    static let artistFragment = "fragment A on Artist { id name urlSafeName aliases discogs bandcamp image country{ urlCode } }"

    static let eventFragment = """
    fragment E on Event { id title date startTime endTime isFestival isMultiDayEvent contentUrl \
    venue{ id name location{ latitude longitude } area{ id name country{ urlCode } } } promoters{ id name isFestival } }
    """

    enum EventKind: String, Sendable {
        case upcoming = "LATEST"
        case past = "PREVIOUS"
    }

    static func artistEvents(slugCount: Int, kind: EventKind, limit: Int) -> String {
        let count = min(max(slugCount, 1), Self.maxBatch)
        let parameters = (0 ..< count).map { "$s\($0):String!" }.joined(separator: ",")
        let fields = (0 ..< count).map { index in
            "a\(index): artist(slug:$s\(index)){ ...A events(limit:\(limit), type: \(kind.rawValue)){ ...E } }"
        }.joined(separator: " ")
        return "query(\(parameters)) { \(fields) }\n\(Self.artistFragment)\n\(Self.eventFragment)"
    }

    static let artistProfile = """
    query($s:String!) { artist(slug:$s){ ...A upcomingEventsCount relatedArtists(limit:12){ id name urlSafeName } labels(limit:10){ id name } } }
    \(ResidentAdvisorQueries.artistFragment)
    """

    static func eventDetail(id: Int) -> String {
        """
        query { event(id:\(id)){ ...E lineup flyerFront artists{ id name urlSafeName } setTimes{ status lineup } childEvents{ id title date } } }
        \(self.eventFragment)
        """
    }

    static func search(count: Int) -> String {
        let total = min(max(count, 1), Self.maxBatch)
        let parameters = (0 ..< total).map { "$t\($0):String!" }.joined(separator: ",")
        let fields = (0 ..< total).map { index in
            "r\(index): search(searchTerm:$t\(index), limit:8, indices:[ARTIST,PROMOTER,CLUB]){ id value searchType contentUrl areaName countryCode }"
        }.joined(separator: " ")
        return "query(\(parameters)) { \(fields) }"
    }

    static func promoter(id: Int) -> String {
        """
        query { promoter(id:\(id)){ id name isFestival website area{ name } upcoming: events(limit:20, type: LATEST){ ...E } \
        past: events(limit:20, type: PREVIOUS){ ...E } } }
        \(self.eventFragment)
        """
    }

    static func venue(id: Int) -> String {
        """
        query { venue(id:\(id)){ id name address location{ latitude longitude } area{ id name country{ urlCode } } \
        upcoming: events(limit:30, type: LATEST){ ...E } past: events(limit:30, type: PREVIOUS){ ...E } topArtists{ id name urlSafeName } } }
        \(self.eventFragment)
        """
    }

    static func eventListings(area: Int, from: SceneDay, to: SceneDay, page: Int) -> String {
        """
        query { eventListings(filters:{ areas:{ eq:\(area) }, listingDate:{ gte:"\(from.isoString)", lte:"\(to.isoString)" } }, \
        pageSize:50, page:\(max(1, page)), sort:{ listingDate:{ order:ASCENDING } }){ totalResults data{ listingDate event{ ...E artists{ id name urlSafeName } } } } }
        \(self.eventFragment)
        """
    }

    static let areas = """
    query($t:String!) { areas(searchTerm:$t){ id name country{ name urlCode } } }
    """

    static var allowedDocuments: [String] {
        [
            artistEvents(slugCount: maxBatch, kind: .upcoming, limit: 20),
            artistEvents(slugCount: maxBatch, kind: .past, limit: 50),
            artistProfile,
            eventDetail(id: 2_556_827),
            search(count: maxBatch),
            promoter(id: 1697),
            venue(id: 1),
            eventListings(area: 44, from: SceneDay(year: 2026, month: 12, day: 3), to: SceneDay(year: 2026, month: 12, day: 6), page: 1),
            areas,
        ]
    }

    private static let forbidden = ["mutation", "ticketing_", "guestlist", "presale", "paymentuser", "bump", "subscription"]

    static func isReadOnly(_ document: String) -> Bool {
        let trimmed = document.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("query") else { return false }
        let lowered = trimmed.lowercased()
        if Self.forbidden.contains(where: lowered.contains) {
            return false
        }
        return lowered.range(of: #"(?<![a-z_])user\s*[({]"#, options: .regularExpression) == nil
    }

    static func aliasCount(_ document: String) -> Int {
        let pattern = #"\b[ar]\d+\s*:\s*(?:artist|search)\("#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return regex.numberOfMatches(in: document, range: NSRange(document.startIndex..., in: document))
    }

    static func isValidSlug(_ slug: String) -> Bool {
        !slug.isEmpty && slug.count <= 80 && slug.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }
}
