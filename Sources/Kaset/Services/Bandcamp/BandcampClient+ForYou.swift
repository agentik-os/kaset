import Foundation

enum BandcampForYouDiscoverSlice: String, Sendable {
    case top
    case new
    case rand
}

extension BandcampClient {
    func forYouDetails(bandID: Int64, tralbumKey: String) async throws -> BandcampTralbumDetails {
        guard let type = tralbumKey.first, let tralbumID = Int64(tralbumKey.dropFirst()) else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        let json = try await self.tralbumDetailsJSON(bandID: bandID, tralbumType: String(type), tralbumID: tralbumID)
        guard let details = BandcampForYouParser.tralbumDetails(json) else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        return details
    }

    func forYouDiscover(
        tag: BandcampForYouTag,
        vinylOnly: Bool,
        slice: BandcampForYouDiscoverSlice,
        size: Int = 20
    ) async throws -> [BandcampForYouPick] {
        let body: [String: Any] = [
            "category_id": vinylOnly ? BandcampFormat.vinyl.rawValue : BandcampFormat.all.rawValue,
            "geoname_id": 0,
            "slice": slice.rawValue,
            "size": size,
            "cursor": "*",
            "include_result_types": ["a", "s"],
            "tag_norm_names": [tag.slug],
        ]
        let json = try await self.postJSON("https://bandcamp.com/api/discover/1/discover_web", body: body)
        let results = json["results"] as? [[String: Any]] ?? []
        let now = Date()
        return results.compactMap { BandcampForYouParser.discoverPick($0, tag: tag, slice: slice.rawValue, now: now) }
    }
}
