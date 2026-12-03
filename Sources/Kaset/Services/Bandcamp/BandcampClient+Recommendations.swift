import Foundation

extension BandcampClient {
    func supporters(of album: BandcampAlbum, count: Int = 40) async throws -> [BandcampSupporter] {
        guard let itemID = album.itemID, let itemType = album.itemType else { return [] }
        let body: [String: Any] = [
            "tralbum_type": itemType,
            "tralbum_id": itemID,
            "reviews_count": 12,
            "thumbs_count": count,
        ]
        let json = try await self.postJSON("https://bandcamp.com/api/tralbumcollectors/2/initial", body: body)
        return BandcampRecommendationsParser.supporters(json)
    }

    func recommendations(forReleases releases: [BandcampItem], sample: Int = 4) async -> [BandcampRecommendation] {
        let targets = Array(releases.filter(\.kind.isRelease).prefix(sample))
        let tasks = targets.map { item in
            Task { () -> [BandcampRecommendation] in
                (try? await self.album(at: item.url).recommendations) ?? []
            }
        }
        var merged: [BandcampRecommendation] = []
        var seen = Set<String>()
        for task in tasks {
            for recommendation in await task.value where seen.insert(recommendation.id).inserted {
                merged.append(recommendation)
            }
        }
        return merged
    }
}
