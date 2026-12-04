import DiggerKit
import Foundation

struct DiggerNightsSnapshot {
    var result: SceneNextNightsResult?
    var isLoading = false
    var updatedAt: Date?
    var seedCount = 0
}

extension DiggerToolbox {
    func runScenes(_ call: DiggerToolCall, origin: DiggerOrigin) async throws -> DiggerToolEnvelope? {
        let tool = call.tool.rawValue
        switch call {
        case let .versionCheck(query):
            return try await .success(tool: tool, payload: self.versionCheck(query))
        case let .sceneSearch(query, limit):
            return await .success(tool: tool, payload: self.sceneSearch(query, limit: limit))
        case let .sceneArtist(subject):
            return await .success(tool: tool, payload: self.sceneArtist(subject))
        case let .sceneLabel(subject):
            return await .success(tool: tool, payload: self.sceneLabel(subject))
        case let .sceneNextNights(limit, refresh):
            return await .success(tool: tool, payload: self.sceneNextNights(limit: limit, refresh: refresh))
        case let .bandcampFollow(url):
            return try await .success(tool: tool, payload: self.bandcampFollow(url, origin: origin))
        default:
            return nil
        }
    }

    func versionCheck(_ query: DiggerVersionQuery) async throws -> DiggerVersionCheck {
        let request = try self.versionRequest(query)
        let model = self.makeVersionCheck(request)
        await model.search()
        return Self.versionResult(model, format: query.format, limit: query.limit)
    }

    func versionRequest(_ query: DiggerVersionQuery) throws(DiggerToolError) -> VersionCheckRequest {
        let format = Self.versionFormat(query.format)
        if query.artist == nil, query.title == nil, let candidate = self.versionCandidate(self) {
            var request = VersionCheckRequest(candidate: candidate, findID: self.memoryStore.find(matching: candidate)?.id)
            request.formatFilter = format
            request.captureVia = .manual
            return request
        }
        let fallback = self.context.vinylQuery()
        let artist = query.artist ?? fallback?.artist ?? ""
        let title = query.title ?? fallback?.title ?? ""
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DiggerToolError(code: DiggerToolError.Code.nothingPlaying, message: "Nothing is playing. Give an artist and a title.")
        }
        return VersionCheckRequest(artist: artist, rawTitle: title, source: .manual, formatFilter: format)
    }

    static func versionFormat(_ format: DiggerVersionFormat) -> VersionFormatFilter {
        switch format {
        case .all: .all
        case .vinyl: .vinyl
        case .cd: .cd
        case .digital: .digital
        }
    }

    static func versionResult(_ model: VersionCheckModel, format: DiggerVersionFormat, limit: Int) -> DiggerVersionCheck {
        let version = model.version
        let status: String = if model.needsToken {
            DiggerVersionStatus.needsToken
        } else if model.errorMessage != nil {
            DiggerVersionStatus.failed
        } else if model.rateLimitedRemaining > 0 {
            DiggerVersionStatus.rateLimited
        } else if model.hasNothingFound {
            DiggerVersionStatus.nothingFound
        } else {
            DiggerVersionStatus.ready
        }
        let message: String? = switch status {
        case DiggerVersionStatus.needsToken: "Add a Discogs token in Kaset → Settings → Digging first."
        case DiggerVersionStatus.rateLimited: "Discogs asked to slow down. The answer has what was checked so far; try again in a minute."
        case DiggerVersionStatus.failed: model.errorMessage
        default: nil
        }
        let matches = model.groups.flatMap { group in model.visibleMatches(in: group).map { (group, $0) } }
        let ordered = matches.sorted { $0.1.verdict.weight > $1.1.verdict.weight }
        return DiggerVersionCheck(
            status: status,
            artist: model.artist,
            title: model.title,
            version: version.displayVersion,
            headline: model.hasSearched ? model.headline : nil,
            format: format.rawValue,
            candidates: ordered.prefix(limit).map { group, match in Self.versionCandidate(match, masterID: group.masterID) },
            ambiguity: model.ambiguity.sentences,
            unchecked: model.uncheckedCount,
            pinnedReleaseId: model.pinnedRelease?.releaseID,
            message: message
        )
    }

    static func versionCandidate(_ match: VersionMatch, masterID: Int?) -> DiggerVersionCandidate {
        let verdict = switch match.verdict {
        case .exact: "exact"
        case .likely: "likely"
        case .otherVersion: "other_version"
        case .notOnRelease: "not_on_release"
        case .unchecked: "unchecked"
        }
        var reasons = match.reasons.map(\.text)
        if case .otherVersion = match.verdict {
            reasons.insert(match.verdict.title, at: 0)
        }
        if let release = match.release {
            return DiggerVersionCandidate(
                releaseId: release.id,
                masterId: release.masterID ?? masterID,
                title: release.title,
                year: release.year.map(String.init) ?? release.released,
                country: release.country,
                catalogNumber: release.labels.first?.catno,
                labels: release.labels.map(\.name),
                formats: release.formats.map(\.name),
                verdict: verdict,
                reasons: reasons,
                trackPosition: match.track?.position,
                url: release.pageURL.absoluteString
            )
        }
        return DiggerVersionCandidate(
            releaseId: match.id,
            masterId: masterID,
            title: match.stub?.title ?? "",
            year: match.stub?.released,
            country: match.stub?.country,
            catalogNumber: match.stub?.catnos.first,
            labels: match.stub?.label.map { [$0] } ?? [],
            formats: match.stub?.majorFormats ?? [],
            verdict: verdict,
            reasons: reasons,
            url: match.pageURL?.absoluteString
        )
    }

    func sceneSearch(_ query: String, limit: Int) async -> DiggerSceneSearch {
        let results = await self.sceneRepository.search(query)
        return Self.sceneSearchResult(results, query: query, limit: limit)
    }

    static func sceneSearchResult(_ results: SceneSearchResults, query: String, limit: Int) -> DiggerSceneSearch {
        DiggerSceneSearch(
            query: query,
            artists: results.artists.prefix(limit).map(self.sceneRef),
            labels: results.labels.prefix(limit).map { label in
                DiggerSceneRef(
                    name: label.name,
                    kind: "label",
                    url: label.discogsID.map { "https://www.discogs.com/label/\($0)" },
                    bandcampURL: label.bandcampURL?.absoluteString,
                    discogsId: label.discogsID
                )
            },
            venues: results.venues.prefix(limit).map { venue in
                DiggerSceneRef(name: venue.name, kind: "venue", detail: venue.placeLine.isEmpty ? nil : venue.placeLine)
            },
            promoters: results.promoters.prefix(limit).map { promoter in
                DiggerSceneRef(
                    name: promoter.name,
                    kind: promoter.isFestival ? "festival" : "promoter",
                    source: promoter.source.rawValue,
                    url: promoter.url?.absoluteString
                )
            }
        )
    }

    static func sceneRef(_ candidate: SceneArtistCandidate) -> DiggerSceneRef {
        var ref = DiggerSceneRef(
            name: candidate.name,
            kind: "artist",
            source: candidate.source.rawValue,
            detail: candidate.detail,
            url: candidate.url?.absoluteString
        )
        switch candidate.source {
        case .musicBrainz: ref.mbid = candidate.externalID
        case .residentAdvisor: ref.raSlug = candidate.externalID
        case .discogs: ref.discogsId = Int(candidate.externalID)
        case .bandcamp: ref.bandcampURL = candidate.url?.absoluteString
        }
        return ref
    }

    func sceneArtist(_ subject: DiggerSceneSubject) async -> DiggerSceneArtistPage {
        let repository = self.sceneRepository
        let ref = SceneArtistRef(
            name: subject.name,
            mbid: subject.mbid,
            raSlug: subject.raSlug,
            discogsID: subject.discogsID,
            bandcampURL: subject.bandcampURL
        )
        let basic = await repository.artistPage(ref, force: false, enrich: false)
        let page = await repository.enrichedArtistPage(basic.artist)
        let similar = await repository.similar(subjectName: page.artist.name, isLabel: false, artist: page.artist, recommendations: [], roster: [])
        return Self.sceneArtistResult(page, similar: similar, limit: subject.limit)
    }

    static func sceneArtistResult(_ page: SceneArtistPage, similar: SceneSimilarResult, limit: Int) -> DiggerSceneArtistPage {
        DiggerSceneArtistPage(
            name: page.artist.name,
            confidence: page.artist.confidence.rawValue,
            labels: page.artist.labels.map(\.name),
            upcoming: page.upcoming.prefix(limit).map { Self.sceneEvent($0) },
            past: page.past.prefix(limit).map { Self.sceneEvent($0) },
            close: page.close.prefix(limit).map { proximity in
                DiggerSceneSimilar(
                    name: proximity.candidate.name,
                    kind: SceneSimilarKind.artist.rawValue,
                    reasons: [SceneProximityEngine.reason(for: proximity)],
                    bandcampURL: proximity.candidate.bandcampURL?.absoluteString,
                    discogsId: proximity.candidate.discogsID,
                    raSlug: proximity.candidate.raSlug
                )
            },
            similarArtists: similar.artists.prefix(limit).map(self.sceneSimilar),
            similarLabels: similar.labels.prefix(limit).map(self.sceneSimilar),
            sources: page.sources.map(\.rawValue).sorted(),
            links: page.artist.links.map(\.url.absoluteString)
        )
    }

    func sceneLabel(_ subject: DiggerSceneSubject) async -> DiggerSceneLabelPage {
        let repository = self.sceneRepository
        let label = SceneLabelRef(name: subject.name, discogsID: subject.discogsID, bandcampURL: subject.bandcampURL)
        let page = await repository.labelPage(label)
        let similar = await repository.similar(
            subjectName: page.label.name,
            isLabel: true,
            artist: nil,
            recommendations: [],
            roster: page.roster.prefix(12).map(\.name),
            subjectURL: page.label.bandcampURL
        )
        return Self.sceneLabelResult(page, similar: similar, limit: subject.limit)
    }

    static func sceneLabelResult(_ page: SceneLabelPage, similar: SceneSimilarResult, limit: Int) -> DiggerSceneLabelPage {
        DiggerSceneLabelPage(
            name: page.label.name,
            discogsId: page.discogs?.id ?? page.label.discogsID,
            profile: page.discogs?.pageURL?.absoluteString,
            roster: page.roster.prefix(limit).map { entry in
                let latest = entry.latestYear.map { String(localized: "latest \(String($0))") }
                return DiggerSceneSimilar(
                    name: entry.name,
                    kind: SceneSimilarKind.artist.rawValue,
                    reasons: [String(localized: "\(entry.releases) releases on the label")] + [latest].compactMap(\.self)
                )
            },
            releases: page.releases.prefix(limit).map { release in
                DiggerSceneLabelRelease(title: release.title, artist: release.artist, year: release.year, catalogNumber: release.catalogNumber)
            },
            showcases: page.showcases.prefix(limit).map { Self.sceneEvent($0) },
            similarLabels: similar.labels.prefix(limit).map(self.sceneSimilar),
            similarArtists: similar.artists.prefix(limit).map(self.sceneSimilar),
            usesDiscogs: similar.usesDiscogs
        )
    }

    func sceneNextNights(limit: Int, refresh: Bool) async -> DiggerSceneNights {
        let model = self.nextNights
        let note = refresh ? Self.refreshSkipNote(loading: model.isLoading, updatedAt: model.updatedAt) : nil
        let force = refresh && note == nil
        await Self.waitBriefly {
            await model.load(force: force)
        } until: {
            !model.isLoading
        }
        return Self.sceneNightsResult(
            DiggerNightsSnapshot(result: model.result, isLoading: model.isLoading, updatedAt: model.updatedAt, seedCount: model.seedCount),
            places: SceneSettings.homePlaces.map(\.name),
            limit: limit,
            note: note
        )
    }

    static func sceneNightsResult(_ snapshot: DiggerNightsSnapshot, places: [String], limit: Int, note: String?) -> DiggerSceneNights {
        let result = snapshot.result
        let isLoading = snapshot.isLoading
        let nights = result?.plan.nights.prefix(limit).map { Self.sceneEvent($0.event, reason: $0.reason) } ?? []
        let festivals = result?.plan.festivals.prefix(limit).map { Self.sceneEvent($0.event, reason: $0.reason) } ?? []
        let status = isLoading ? DiggerListStatus.loading : (nights.isEmpty && festivals.isEmpty ? DiggerListStatus.empty : DiggerListStatus.ready)
        var message = note
        if places.isEmpty, message == nil {
            message = "No home place is set, so only festivals and nights from followed artists are matched. The user sets places on the Next nights page."
        }
        return DiggerSceneNights(
            status: status,
            updatedAt: snapshot.updatedAt.map { $0.formatted(.iso8601) },
            places: places,
            seedCount: snapshot.seedCount,
            nights: nights,
            festivals: festivals,
            possibleMatches: result?.possible.count ?? 0,
            sourcesSearched: result?.sourcesSearched.map(\.rawValue) ?? [],
            residentAdvisorRefused: result?.raRefused ?? false,
            note: message
        )
    }

    static func sceneEvent(_ event: SceneEvent, reason: String? = nil) -> DiggerSceneEvent {
        let url = event.officialURL ?? event.infoURL ?? event.sources.lazy.compactMap(\.url).first
        let place = event.venue?.placeLine
        return DiggerSceneEvent(
            id: event.id,
            title: event.title,
            date: event.day?.isoString,
            endDate: event.endDay?.isoString,
            venue: event.venue?.name,
            place: place?.isEmpty == false ? place : nil,
            isFestival: event.isFestival,
            lineup: event.lineup.prefix(12).map(\.displayName),
            sources: event.sources.map(\.source.rawValue),
            url: url?.absoluteString,
            reason: reason?.isEmpty == false ? reason : nil
        )
    }

    static func sceneSimilar(_ item: SceneSimilarItem) -> DiggerSceneSimilar {
        DiggerSceneSimilar(
            name: item.name,
            kind: item.kind.rawValue,
            reasons: item.reasons.map(\.text),
            bandcampURL: item.bandcampURL?.absoluteString,
            discogsId: item.discogsID,
            raSlug: item.raSlug
        )
    }

    func bandcampFollow(_ url: URL, origin: DiggerOrigin) async throws -> DiggerActionResult {
        guard self.isBandcampSignedIn() else {
            return DiggerActionResult(status: DiggerFollowStatus.notSignedIn, message: "Sign in to Bandcamp in Kaset first.", url: url.absoluteString)
        }
        let band = try await self.fetchBandcampBand(url)
        guard let bandID = band.bandID else {
            throw DiggerToolError(code: DiggerToolError.Code.notFound, message: "Kaset could not read this Bandcamp artist or label.")
        }
        if self.isBandcampFollowing(bandID) {
            return DiggerActionResult(status: DiggerFollowStatus.alreadyFollowing, title: band.name, url: band.url.absoluteString)
        }
        let approval = await self.autonomy.approve(.follow, origin: origin) {
            await self.confirmFollow(band.name, origin)
        }
        guard approval != .declined else {
            return DiggerActionResult(status: DiggerFollowStatus.declined, message: "The user said no.", title: band.name, url: band.url.absoluteString)
        }
        guard !self.isBandcampFollowing(bandID) else {
            self.refund(approval, .follow)
            return DiggerActionResult(status: DiggerFollowStatus.alreadyFollowing, title: band.name, url: band.url.absoluteString)
        }
        let setFollowing = self.setBandcampFollowing
        do {
            try await setFollowing(bandID, band.url, true)
        } catch {
            self.refund(approval, .follow)
            throw error
        }
        if approval.isAutonomous {
            self.offerUndo(String(localized: "DIGGER followed \(band.name) on Bandcamp")) {
                try await setFollowing(bandID, band.url, false)
            }
        }
        return DiggerActionResult(
            status: DiggerFollowStatus.followed,
            message: self.autonomyNote(approval, .follow),
            title: band.name,
            url: band.url.absoluteString
        )
    }

    func refund(_ approval: DiggerAutonomy.Approval, _ action: DiggerAutonomy.Action) {
        guard let day = approval.reservedDay else { return }
        self.autonomy.release(action, day: day)
    }

    func autonomyNote(_ approval: DiggerAutonomy.Approval, _ action: DiggerAutonomy.Action) -> String? {
        guard approval.isAutonomous else { return nil }
        return "Done on its own within today's quota (\(self.autonomy.used(action)) of \(self.autonomy.quota(action))). The user can undo it from the toast or the activity log in Kaset."
    }

    static func liveShowUndo(_ message: String, undo: @escaping @MainActor () async throws -> Void) {
        let toasts = UndoToastCenter.shared
        toasts.show(message, systemImage: "sparkles", undo: {
            Task { @MainActor in
                do {
                    try await undo()
                } catch {
                    toasts.showError(error.localizedDescription)
                }
            }
        })
    }
}
