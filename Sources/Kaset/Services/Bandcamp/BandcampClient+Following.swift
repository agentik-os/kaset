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

    func tralbumDetailsJSON(bandID: Int64, tralbumType: String, tralbumID: Int64) async throws -> [String: Any] {
        let body: [String: Any] = [
            "band_id": bandID,
            "tralbum_type": tralbumType,
            "tralbum_id": tralbumID,
        ]
        return try await self.postJSON(
            "https://bandcamp.com/api/mobile/25/tralbum_details",
            body: body,
            sendCookies: false
        )
    }

    func tralbumSummary(_ entry: BandcampDiscographyEntry) async throws -> BandcampTralbumSummary {
        let json = try await self.tralbumDetailsJSON(
            bandID: entry.bandID,
            tralbumType: entry.tralbumType,
            tralbumID: entry.itemID
        )
        guard let summary = BandcampFollowParser.tralbumSummary(json) else {
            throw BandcampError.parse(String(localized: "album page"))
        }
        return summary
    }

    func latestReleases(of followed: BandcampItem, limit: Int = 3) async throws -> [BandcampFollowRelease] {
        guard let bandID = Int64(followed.tralbumKey?.dropFirst() ?? "") else { return [] }
        do {
            let entries = try await BandcampFollowParser.newest(self.discography(bandID: bandID), limit: limit)
            let results = await withTaskGroup(of: (Int, Result<BandcampTralbumSummary, Error>).self) { group in
                for (index, entry) in entries.enumerated() {
                    group.addTask {
                        do {
                            return try await (index, .success(self.tralbumSummary(entry)))
                        } catch {
                            return (index, .failure(error))
                        }
                    }
                }
                var collected = [Result<BandcampTralbumSummary, Error>?](repeating: nil, count: entries.count)
                for await (index, result) in group {
                    collected[index] = result
                }
                return collected.compactMap(\.self)
            }
            let releases = zip(entries, results).compactMap { entry, result -> BandcampFollowRelease? in
                guard case let .success(summary) = result else { return nil }
                return BandcampFollowParser.release(entry: entry, summary: summary, sourceName: followed.title)
            }
            if releases.isEmpty, case let .failure(error)? = results.first {
                throw error
            }
            return releases
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            DiagnosticsLogger.api.error("Bandcamp: could not read the releases of a followed page: \(error.localizedDescription)")
            throw error
        }
    }

    func labelArtists(at url: URL) async -> [BandcampItem] {
        let rosterURL = BandcampClient.bandRoot(of: url).appendingPathComponent("artists")
        guard let html = try? await self.getHTML(rosterURL) else { return [] }
        return BandcampLinksParser.labelArtists(fromHTML: html)
    }
}
