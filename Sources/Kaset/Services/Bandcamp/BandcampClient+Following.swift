import Foundation

extension BandcampClient {
    func discography(bandID: Int64) async throws -> [BandcampDiscographyEntry] {
        let json = try await self.postJSON(
            "https://bandcamp.com/api/mobile/25/band_details",
            body: ["band_id": bandID],
            sendCookies: false
        )
        if json["error"] as? Bool == true {
            throw BandcampError.rejected(json["error_message"] as? String ?? "")
        }
        return BandcampFollowParser.discography(json)
    }

    func tralbumSummary(_ entry: BandcampDiscographyEntry) async throws -> BandcampTralbumSummary {
        let body: [String: Any] = [
            "band_id": entry.bandID,
            "tralbum_type": entry.tralbumType,
            "tralbum_id": entry.itemID,
        ]
        let json = try await self.postJSON(
            "https://bandcamp.com/api/mobile/25/tralbum_details",
            body: body,
            sendCookies: false
        )
        guard let summary = BandcampFollowParser.tralbumSummary(json) else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        return summary
    }

    func latestReleases(of followed: BandcampItem, limit: Int = 3) async -> [BandcampFollowRelease] {
        guard let bandID = Int64(followed.tralbumKey?.dropFirst() ?? "") else { return [] }
        do {
            let entries = try await BandcampFollowParser.newest(self.discography(bandID: bandID), limit: limit)
            let summaries = await withTaskGroup(of: (Int, BandcampTralbumSummary?).self) { group in
                for (index, entry) in entries.enumerated() {
                    group.addTask {
                        await (index, try? self.tralbumSummary(entry))
                    }
                }
                var collected = [BandcampTralbumSummary?](repeating: nil, count: entries.count)
                for await (index, summary) in group {
                    collected[index] = summary
                }
                return collected
            }
            return zip(entries, summaries).compactMap { entry, summary in
                summary.map { BandcampFollowParser.release(entry: entry, summary: $0, sourceName: followed.title) }
            }
        } catch is CancellationError {
            return []
        } catch {
            DiagnosticsLogger.api.error("Bandcamp: could not read the releases of a followed page: \(error.localizedDescription)")
            return []
        }
    }

    func labelArtists(at url: URL) async -> [BandcampItem] {
        let rosterURL = BandcampClient.bandRoot(of: url).appendingPathComponent("artists")
        guard let html = try? await self.getHTML(rosterURL) else { return [] }
        return BandcampLinksParser.labelArtists(fromHTML: html)
    }
}
