import Foundation

extension BandcampClient {
    func bandDetails(bandID: Int64) async throws -> BandcampBandDetails {
        let json = try await self.postJSON(
            "https://bandcamp.com/api/mobile/25/band_details",
            body: ["band_id": bandID],
            sendCookies: false
        )
        if json["error"] as? Bool == true {
            throw BandcampError.rejected(json["error_message"] as? String ?? "")
        }
        guard let details = BandcampCatalogParser.bandDetails(json) else {
            throw BandcampError.parse(String(localized: "artist page"))
        }
        return details
    }

    func releaseDetails(
        bandID: Int64,
        tralbumType: String,
        tralbumID: Int64,
        merchFormats: Set<BandcampPhysicalFormat> = []
    ) async throws -> (details: BandcampReleaseDetails, tracks: [BandcampTrack]) {
        let body: [String: Any] = [
            "band_id": bandID,
            "tralbum_type": tralbumType,
            "tralbum_id": tralbumID,
        ]
        let json = try await self.postJSON(
            "https://bandcamp.com/api/mobile/25/tralbum_details",
            body: body,
            sendCookies: false
        )
        if json["error"] as? Bool == true {
            throw BandcampError.rejected(json["error_message"] as? String ?? "")
        }
        guard let details = BandcampCatalogParser.releaseDetails(json, merchFormats: merchFormats, fallbackBandID: bandID)
        else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        return (details, BandcampCatalogParser.streamableTracks(json))
    }
}
