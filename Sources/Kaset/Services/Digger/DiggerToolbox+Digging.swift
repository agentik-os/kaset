import DiggerKit
import Foundation

struct DiggerLikeTarget {
    let key: String
    let title: String
    let artist: String?
    let source: DiggerPlaybackSource
    let writesAccount: Bool
    let isLiked: @MainActor () -> Bool
    let like: @MainActor () -> Task<Void, Never>?
    var isPending: @MainActor () -> Bool = { false }
    var wroteAccount: (@MainActor () -> Bool)?
}

@MainActor
private final class DiggerWaitState {
    var finished = false
}

extension DiggerToolbox {
    static let listWait: Duration = .seconds(150)
    static let agentRefreshCooldown: TimeInterval = 600

    func runDigging(_ call: DiggerToolCall, origin: DiggerOrigin) async throws -> DiggerToolEnvelope? {
        let tool = call.tool.rawValue
        switch call {
        case let .memorySearch(query):
            return try .success(tool: tool, payload: self.memorySearch(query))
        case let .memorySave(save):
            return try await .success(tool: tool, payload: self.memorySave(save, origin: origin))
        case let .crateSuggest(suggestion):
            return try .success(tool: tool, payload: self.crateSuggest(suggestion))
        case .likeCurrent:
            return try await .success(tool: tool, payload: self.likeCurrent(origin: origin))
        case let .influenceList(query):
            return await .success(tool: tool, payload: self.influenceList(query))
        case let .foryouList(limit, refresh):
            return await .success(tool: tool, payload: self.forYouList(limit: limit, refresh: refresh))
        case let .dataChores(request):
            return try await .success(tool: tool, payload: self.dataChores(request))
        default:
            return nil
        }
    }

    func memorySearch(_ query: DiggerMemoryQuery) throws -> DiggerMemoryResults {
        let access = self.memoryAccess()
        let store = self.memoryStore
        if let crateID = query.crateID, store.crate(id: crateID) == nil {
            throw DiggerToolError(code: DiggerToolError.Code.notFound, message: "No crate has this id. Run memory_search to list the crates.")
        }
        let finds = try Self.mapAgentError {
            try store.agentSearch(
                query: query.query,
                filter: Self.filter(query.status),
                use: query.use.flatMap(Self.use),
                crateID: query.crateID,
                limit: query.limit,
                access: access
            )
        }
        var crates: [DiggerMemoryCrate] = []
        if query.includeCrates {
            let needle = query.query.map(DigIdentity.normalize) ?? ""
            crates = try Self.mapAgentError { try store.agentCrates(access: access) }
                .filter { needle.isEmpty || DigIdentity.normalize("\($0.name) \($0.purpose)").contains(needle) || query.crateID == $0.id }
                .prefix(DiggerTool.maxResults)
                .map(Self.crate)
        }
        return DiggerMemoryResults(
            query: query.query,
            status: query.status.rawValue,
            notesIncluded: access.canReadNotes,
            finds: finds.map(Self.find),
            crates: crates
        )
    }

    func memorySave(_ save: DiggerMemorySave, origin: DiggerOrigin) async throws -> DiggerMemoryWrite {
        let store = self.memoryStore
        let access = self.memoryAccess()
        if case let .existing(id) = save.target {
            try Self.mapAgentError { try store.agentNote(id, text: save.reason, source: save.source, access: access) }
            let find = store.find(id: id)
            return DiggerMemoryWrite(
                status: DiggerMemoryWrite.Status.noteAdded,
                findID: id.uuidString,
                title: find?.subject.title,
                artist: find?.subject.artist
            )
        }
        guard access.canRead, access.canSuggest else {
            throw Self.toolError(DigAgentError.suggestionsDisabled)
        }
        let candidate = try await self.candidate(for: save)
        let result = try Self.mapAgentError {
            try store.agentCapture(candidate, reason: save.reason, source: save.source, engine: origin.engineName, access: access)
        }
        let find = store.find(id: result.id)
        return DiggerMemoryWrite(
            status: result.alreadyInMemory ? DiggerMemoryWrite.Status.alreadyInMemory : DiggerMemoryWrite.Status.added,
            findID: result.id.uuidString,
            title: find?.subject.title ?? candidate.subject.title,
            artist: find?.subject.artist ?? candidate.subject.artist
        )
    }

    func crateSuggest(_ suggestion: DiggerCrateSuggestion) throws -> DiggerMemoryWrite {
        let store = self.memoryStore
        let access = self.memoryAccess()
        let (crateID, newName): (UUID?, String?) = switch suggestion.crate {
        case let .existing(id): (id, nil)
        case let .new(name): (nil, name)
        }
        let target = try Self.mapAgentError {
            try store.agentSuggest(
                crateID: crateID,
                newCrateName: newName,
                findIDs: suggestion.findIDs,
                reason: suggestion.reason,
                source: suggestion.source,
                access: access
            )
        }
        return DiggerMemoryWrite(
            status: DiggerMemoryWrite.Status.suggested,
            crateID: target.uuidString,
            count: suggestion.findIDs.count,
            title: store.crate(id: target)?.name,
            message: "The user accepts or dismisses each suggestion in Kaset."
        )
    }

    func likeCurrent(origin: DiggerOrigin) async throws -> DiggerActionResult {
        guard let target = self.likeTarget(self.context) else {
            throw DiggerToolError(code: DiggerToolError.Code.nothingPlaying, message: "Nothing is playing, so there is nothing to like.")
        }
        if target.isLiked() {
            return DiggerActionResult(status: DiggerLikeStatus.alreadyLiked, title: target.title, artist: target.artist)
        }
        let approval = await self.autonomy.approve(.like, origin: origin) {
            await self.confirmLike(target, origin)
        }
        guard approval != .declined else {
            return DiggerActionResult(status: DiggerLikeStatus.declined, message: "The user said no.", title: target.title, artist: target.artist)
        }
        guard let current = self.likeTarget(self.context), current.key == target.key else {
            self.refund(approval, .like)
            return DiggerActionResult(
                status: DiggerLikeStatus.declined,
                message: "The track changed before the user answered, so Kaset liked nothing.",
                title: target.title,
                artist: target.artist
            )
        }
        if current.isLiked() {
            self.refund(approval, .like)
            return DiggerActionResult(status: DiggerLikeStatus.alreadyLiked, title: current.title, artist: current.artist)
        }
        let task = current.like()
        await task?.value
        guard current.isLiked() else {
            self.refund(approval, .like)
            if task == nil, current.isPending() {
                return DiggerActionResult(
                    status: DiggerLikeStatus.pending,
                    message: "Kaset is already liking this release. Check the player bar in a moment and don't ask again.",
                    title: current.title,
                    artist: current.artist
                )
            }
            throw DiggerToolError(code: DiggerToolError.Code.requestFailed, message: "Kaset could not like it. Try again from the player bar.")
        }
        if approval.isAutonomous {
            self.offerLikeUndo(current)
        }
        let wroteAccount = current.wroteAccount?() ?? current.writesAccount
        return DiggerActionResult(
            status: wroteAccount ? DiggerLikeStatus.liked : DiggerLikeStatus.savedToMemory,
            message: self.autonomyNote(approval, .like),
            title: current.title,
            artist: current.artist
        )
    }

    private func offerLikeUndo(_ target: DiggerLikeTarget) {
        let likeTarget = self.likeTarget
        let context = self.context
        self.offerUndo(String(localized: "DIGGER liked “\(target.title)”")) {
            guard let current = likeTarget(context), current.key == target.key else {
                throw DiggerUndoError.trackChanged
            }
            guard current.isLiked() else { return }
            await current.like()?.value
            guard !current.isLiked() else { throw DiggerUndoError.unlikeFailed }
        }
    }

    func influenceList(_ query: DiggerInfluenceQuery) async -> DiggerInfluenceList {
        let model = BandcampInfluenceModel.shared
        guard let fan = BandcampAccount.shared.fan else {
            return DiggerInfluenceList(status: DiggerListStatus.notSignedIn, followedCount: 0, releases: [], influences: [])
        }
        let wantsInfluences = query.section != .releases
        let refreshNote = query.refresh
            ? Self.refreshSkipNote(loading: model.isLoading || model.candidatesLoading, updatedAt: model.lastUpdated)
            : nil
        let force = query.refresh && refreshNote == nil
        await Self.waitBriefly {
            if force {
                await model.refresh(fan: fan)
            } else {
                await model.load(fan: fan)
            }
        } until: {
            !model.isLoading && !(wantsInfluences && model.candidatesLoading)
        }
        let releases = query.section == .influences ? [] : model.releases
            .filter { !query.unheardOnly || !model.isHeard($0) }
            .prefix(query.limit)
            .map { Self.influenceRelease($0, heard: model.isHeard($0), owned: model.isOwned($0)) }
        let influences = query.section == .releases ? [] : model.visibleCandidates
            .filter { !model.isFollowing($0) }
            .prefix(query.limit)
            .map(Self.influenceCandidate)
        let loading = model.isLoading || (wantsInfluences && model.candidatesLoading)
        let status = loading ? DiggerListStatus.loading
            : (releases.isEmpty && influences.isEmpty ? DiggerListStatus.empty : DiggerListStatus.ready)
        return DiggerInfluenceList(
            status: status,
            updatedAt: model.lastUpdated.map { $0.formatted(.iso8601) },
            followedCount: model.followed.count,
            releases: Array(releases),
            influences: Array(influences),
            note: refreshNote
        )
    }

    func forYouList(limit: Int, refresh: Bool) async -> DiggerForYouList {
        let model = BandcampForYouModel.shared
        guard let fan = BandcampAccount.shared.fan else {
            return DiggerForYouList(status: DiggerListStatus.notSignedIn, picks: [])
        }
        model.appear(fan: fan)
        var refreshNote: String?
        if refresh {
            refreshNote = Self.refreshSkipNote(loading: model.isLoading, updatedAt: model.updatedAt)
            if refreshNote == nil {
                model.refresh()
            }
        }
        await Self.waitBriefly {} until: {
            !model.isLoading
        }
        let picks = Self.forYouPicks(hero: model.hero, sections: model.sections, limit: limit)
        let status = model.isLoading ? DiggerListStatus.loading : (picks.isEmpty ? DiggerListStatus.empty : DiggerListStatus.ready)
        return DiggerForYouList(status: status, updatedAt: model.updatedAt.map { $0.formatted(.iso8601) }, picks: picks, note: refreshNote)
    }

    static func refreshSkipNote(loading: Bool, updatedAt: Date?, now: Date = Date()) -> String? {
        if loading {
            return "A Bandcamp load is already running, so Kaset did not start another one. Ask again without refresh in a minute."
        }
        if let updatedAt, now.timeIntervalSince(updatedAt) < Self.agentRefreshCooldown {
            return "This list is less than 10 minutes old, so Kaset kept it instead of reloading from Bandcamp."
        }
        return nil
    }

    func dataChores(_ request: DiggerChoreRequest) async throws -> DiggerChoreResult {
        let items = try await self.choreItems(request)
        let wantsOllama = request.engine == .ollama || (request.engine == .auto && self.choresOnOllama())
        guard wantsOllama else {
            return DiggerChores.builtin(request, items: items)
        }
        guard !items.isEmpty else {
            return DiggerChores.builtin(request, items: items)
        }
        guard let model = await self.choreModel() else {
            if request.engine == .ollama {
                throw DiggerToolError(code: DiggerToolError.Code.notConfigured, message: "Ollama isn't running or has no model.")
            }
            return DiggerChores.builtin(request, items: items, note: "Ollama isn't running, so Kaset used built-in rules.")
        }
        do {
            let content = try await self.runChore(DiggerChores.ollamaRequest(model: model, request: request, items: items))
            if let result = DiggerChores.result(fromOllama: content, model: model, request: request, items: items) {
                return result
            }
            return DiggerChores.builtin(request, items: items, note: "The local model's answer could not be used, so Kaset used built-in rules.")
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if request.engine == .ollama {
                throw Self.requestError(error)
            }
            return DiggerChores.builtin(request, items: items, note: "Ollama failed (\(error.localizedDescription)), so Kaset used built-in rules.")
        }
    }

    private func choreItems(_ request: DiggerChoreRequest) async throws -> [DiggerChoreItem] {
        switch request.scope {
        case .memory:
            let access = self.memoryAccess()
            let finds = try Self.mapAgentError {
                try self.memoryStore.agentSearch(query: request.query, filter: .all, limit: request.limit, access: access)
            }
            return finds.map { find in
                DiggerChoreItem(
                    ref: find.id.uuidString,
                    title: [find.title, find.version.map { "(\($0))" }].compactMap(\.self).joined(separator: " "),
                    artist: find.artist,
                    tags: find.tags + find.uses,
                    detail: [find.label, find.catalogNumber, find.verdict, find.liked ? "liked" : nil].compactMap(\.self).joined(separator: " · ")
                )
            }
        case .influence:
            let list = await self.influenceList(DiggerInfluenceQuery(section: .releases, unheardOnly: false, limit: request.limit))
            return list.releases.map { release in
                DiggerChoreItem(
                    ref: release.url,
                    title: release.title,
                    artist: release.artist,
                    tags: [release.format].compactMap(\.self),
                    detail: ["via \(release.via)", release.releaseDate, release.heard ? "heard" : nil].compactMap(\.self).joined(separator: " · ")
                )
            }
        case .foryou:
            let list = await self.forYouList(limit: request.limit, refresh: false)
            return list.picks.map { pick in
                DiggerChoreItem(ref: pick.url, title: pick.title, artist: pick.artist, tags: pick.tags, detail: pick.reason)
            }
        }
    }

    private func candidate(for save: DiggerMemorySave) async throws -> DigCaptureCandidate {
        switch save.target {
        case .existing:
            throw DiggerToolError.invalidArgument("find_id", "use find_id only to add a note.")
        case .nowPlaying:
            guard let candidate = self.nowPlayingCandidate() else {
                throw DiggerToolError(code: DiggerToolError.Code.nothingPlaying, message: "Nothing is playing. Give a url or a video_id.")
            }
            return candidate
        case let .videoID(id):
            return try Self.videoCandidate(id: id, music: true, pageURL: DigCaptureCandidateFactory.musicURL(videoId: id), save: save)
        case let .url(url):
            if let host = url.host(), DiggerBandcampURL.isBandcampHost(host) {
                return try await self.bandcampCandidate(url, save: save)
            }
            if let id = DiggerMemoryURL.videoID(in: url) {
                return try Self.videoCandidate(id: id, music: DiggerMemoryURL.isMusicHost(url), pageURL: url, save: save)
            }
            if let releaseID = DiggerMemoryURL.discogsReleaseID(in: url) {
                let title = try Self.requiredTitle(save)
                let subject = DigSubject(
                    kind: .release,
                    title: title,
                    artist: save.artist,
                    version: save.version,
                    ids: DigIdentifiers(discogsReleaseId: releaseID)
                )
                return DigCaptureCandidate(subject: subject, source: .discogs, pageURL: url)
            }
            throw DiggerToolError.invalidArgument("url", "Kaset can't read a release from this URL.")
        }
    }

    private func bandcampCandidate(_ url: URL, save: DiggerMemorySave) async throws -> DigCaptureCandidate {
        do {
            let album = try await self.fetchBandcampAlbum(url)
            return Self.bandcampPageCandidate(album, requestedTitle: save.title)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let title = try Self.requiredTitle(save)
            let isTrack = url.path.contains("/track/")
            let subject = DigSubject(
                kind: isTrack ? .track : .release,
                title: title,
                artist: save.artist,
                version: save.version,
                ids: isTrack ? DigIdentifiers(bandcampTrackURL: url) : DigIdentifiers(bandcampAlbumURL: url)
            )
            return DigCaptureCandidate(subject: subject, source: .bandcamp, pageURL: url)
        }
    }

    static func bandcampPageCandidate(_ album: BandcampAlbum, requestedTitle: String? = nil) -> DigCaptureCandidate {
        guard album.url.path().contains("/track/") || album.itemType == "t" else {
            return DigCaptureCandidateFactory.bandcampAlbum(album)
        }
        var candidate: DigCaptureCandidate
        if let track = album.tracks.first(where: { $0.albumURL == album.url }) ?? album.tracks.first {
            candidate = DigCaptureCandidateFactory.bandcampTrack(track)
            candidate.subject.ids.bandcampTrackURL = album.url
            candidate.pageURL = album.url
        } else {
            let title = requestedTitle.flatMap { $0.isEmpty ? nil : String($0.prefix(300)) } ?? album.title
            let split = DigVersionParser.split(title)
            let subject = DigSubject(
                kind: .track,
                title: split.title,
                artist: album.artist.isEmpty ? nil : album.artist,
                version: split.version,
                release: album.title == title ? nil : album.title,
                artworkURL: album.artURL,
                ids: DigIdentifiers(bandcampTrackURL: album.url)
            )
            candidate = DigCaptureCandidate(subject: subject, source: .bandcamp, pageURL: album.url)
        }
        candidate.subject.ids.bandcampTralbumKey = album.tralbumKey
        candidate.subject.year = album.releaseDate.map { Calendar(identifier: .gregorian).component(.year, from: $0) }
        return candidate
    }

    func nowPlayingCandidate() -> DigCaptureCandidate? {
        let routesToVideo = self.context.arbiter?.routesMediaKeysToVideo ?? false
        if let player = self.context.playerService, let youtube = self.context.youtubePlayerService {
            return DiggingNowPlaying.activeCandidate(
                appSource: self.context.arbiter?.activeSource ?? SettingsManager.shared.appSource,
                routesToVideo: routesToVideo,
                playerService: player,
                youtubePlayer: youtube,
                tracklistProvider: nil
            )
        }
        return DiggingNowPlaying.bandcampCandidate()
    }

    private static func videoCandidate(id: String, music: Bool, pageURL: URL?, save: DiggerMemorySave) throws -> DigCaptureCandidate {
        let title = try Self.requiredTitle(save)
        let subject = DigSubject(
            kind: music ? .track : .video,
            title: title,
            artist: save.artist,
            version: save.version,
            ids: music ? DigIdentifiers(ytmVideoId: id) : DigIdentifiers(youtubeVideoId: id)
        )
        let container = DigContainer(title: title, url: pageURL, channel: save.artist, videoId: id)
        return DigCaptureCandidate(subject: subject, source: music ? .youtubeMusic : .youtube, pageURL: pageURL, container: container)
    }

    private static func requiredTitle(_ save: DiggerMemorySave) throws -> String {
        guard let title = save.title, !title.isEmpty else {
            throw DiggerToolError.missingArgument("title")
        }
        return String(title.prefix(300))
    }

    static func waitBriefly(
        for wait: Duration = DiggerToolbox.listWait,
        _ start: @escaping @MainActor () async -> Void,
        until done: @MainActor () -> Bool
    ) async {
        let state = DiggerWaitState()
        Task { @MainActor in
            await start()
            state.finished = true
        }
        let deadline = ContinuousClock.now.advanced(by: wait)
        try? await Task.sleep(for: .milliseconds(50))
        while !(state.finished && done()), ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    static func mapAgentError<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as DigAgentError {
            throw Self.toolError(error)
        }
    }

    static func toolError(_ error: DigAgentError) -> DiggerToolError {
        switch error {
        case .memoryDisabled:
            DiggerToolError(
                code: DiggerToolError.Code.memoryDisabled,
                message: "The user turned off DIGGER's access to the digging memory in Settings."
            )
        case .suggestionsDisabled:
            DiggerToolError(
                code: DiggerToolError.Code.suggestionsDisabled,
                message: "The user turned off DIGGER's suggestions to the digging memory in Settings."
            )
        case .notFound:
            DiggerToolError(code: DiggerToolError.Code.notFound, message: "No find or crate has this id. Run memory_search first.")
        case .readOnly:
            DiggerToolError(code: DiggerToolError.Code.readOnly, message: "The digging memory is read-only in this version of Kaset.")
        case let .invalidArguments(field):
            DiggerToolError.invalidArgument(field, "check the value and its length.")
        }
    }

    static func filter(_ status: DiggerMemoryStatus) -> DigFindFilter {
        switch status {
        case .all: .all
        case .toRelisten: .toRelisten
        case .due: .due
        case .kept: .kept
        case .wanted: .wanted
        case .owned: .owned
        case .liked: .liked
        case .passed: .passed
        }
    }

    static func use(_ use: DiggerMemoryUse) -> DigUse {
        switch use {
        case .opening: .opening
        case .build: .build
        case .tension: .tension
        case .peak: .peak
        case .breather: .breather
        case .closing: .closing
        case .homeListening: .homeListening
        case .reference: .reference
        }
    }

    static func find(_ summary: DigAgentFindSummary) -> DiggerMemoryFind {
        DiggerMemoryFind(
            id: summary.id.uuidString,
            kind: summary.kind,
            title: summary.title,
            artist: summary.artist,
            version: summary.version,
            label: summary.label,
            catalogNumber: summary.catalogNumber,
            liked: summary.liked,
            verdict: summary.verdict,
            acquisition: summary.acquisition,
            uses: summary.uses,
            tags: summary.tags,
            revisitAfter: summary.revisitAfter.map { $0.formatted(.iso8601.year().month().day()) },
            heardOn: summary.firstHeard?.source,
            heardURL: summary.firstHeard?.url?.absoluteString,
            heardIn: summary.firstHeard?.container,
            position: summary.firstHeard?.position,
            bandcampURL: summary.links.bandcampURL?.absoluteString,
            ytmVideoId: summary.links.ytmVideoId,
            youtubeVideoId: summary.links.youtubeVideoId,
            discogsReleaseId: summary.links.discogsReleaseId,
            why: summary.why.flatMap { $0.isEmpty ? nil : $0 },
            diggerNotes: summary.diggerNotes
        )
    }

    static func crate(_ summary: DigAgentCrateSummary) -> DiggerMemoryCrate {
        DiggerMemoryCrate(
            id: summary.id.uuidString,
            name: summary.name,
            purpose: summary.purpose.isEmpty ? nil : summary.purpose,
            gigDate: summary.gigDate.map { $0.formatted(.iso8601.year().month().day()) },
            entryCount: summary.entryCount,
            pendingSuggestions: summary.pendingSuggestions,
            budget: summary.budget?.formatted,
            remaining: summary.remaining?.formatted
        )
    }

    static func influenceRelease(_ release: BandcampInfluenceRelease, heard: Bool, owned: Bool) -> DiggerInfluenceRelease {
        let item = release.item()
        return DiggerInfluenceRelease(
            title: item.title,
            artist: item.artist ?? release.details.artist,
            url: item.url.absoluteString,
            artURL: item.artURL?.absoluteString,
            via: release.source.name,
            releaseDate: release.releaseDate.map { $0.formatted(.iso8601.year().month().day()) },
            upcoming: release.isUpcoming(now: Date()),
            heard: heard,
            owned: owned,
            format: item.physicalFormat
        )
    }

    static func influenceCandidate(_ candidate: BandcampInfluenceCandidate) -> DiggerInfluenceCandidate {
        let reasons = candidate.evidence.map { evidence -> String in
            switch evidence {
            case let .recommendedOn(seed, count):
                if let count {
                    return "Recommended on \(seed.title), supported by \(count) fans"
                }
                return "Recommended on \(seed.title)"
            case let .onRoster(labelName, _):
                return "On the roster of \(labelName)"
            case let .releasesFollowedArtists(names):
                return "Releases artists you follow: \(names.joined(separator: ", "))"
            }
        }
        var unique: [String] = []
        for reason in reasons where !unique.contains(reason) {
            unique.append(reason)
        }
        return DiggerInfluenceCandidate(
            name: candidate.name,
            url: candidate.url?.absoluteString,
            kind: candidate.isLabel ? .label : .artist,
            location: candidate.location,
            reasons: Array(unique.prefix(6)),
            score: (candidate.score * 100).rounded() / 100
        )
    }

    static func forYouPicks(hero: [BandcampForYouPick], sections: [BandcampForYouSection], limit: Int) -> [DiggerForYouPick] {
        var seen = Set<String>()
        var picks: [DiggerForYouPick] = []
        let grouped = [(String?.none, hero)] + sections.map { (Optional($0.title), $0.picks) }
        for (section, list) in grouped {
            for pick in list where seen.insert(pick.id).inserted {
                picks.append(DiggerForYouPick(
                    title: pick.item.title,
                    artist: pick.item.artist,
                    url: (pick.resolvedURL ?? pick.item.url).absoluteString,
                    artURL: pick.item.artURL?.absoluteString,
                    reason: pick.primaryReason?.full,
                    source: pick.source.text,
                    section: section,
                    label: pick.label,
                    tags: pick.tags.map(\.name),
                    vinyl: pick.isVinyl,
                    preorder: pick.isPreorder,
                    releaseDate: pick.releaseDate.map { $0.formatted(.iso8601.year().month().day()) }
                ))
                if picks.count >= limit {
                    return picks
                }
            }
        }
        return picks
    }

    static func liveLikeTarget(_ context: DiggerContextProvider) -> DiggerLikeTarget? {
        let controller = DiggingLikeController.shared
        let playing = context.nowPlaying()
        switch playing.source {
        case .bandcamp:
            let player = BandcampPlayerService.shared
            guard let track = player.currentTrack else { return nil }
            return DiggerLikeTarget(
                key: "bandcamp:\(track.albumURL?.absoluteString ?? "")#\(track.title)",
                title: track.title,
                artist: track.artist.isEmpty ? nil : track.artist,
                source: .bandcamp,
                writesAccount: BandcampAccount.shared.isSignedIn && track.albumURL != nil,
                isLiked: { controller.isBandcampLiked(track) },
                like: { controller.toggleBandcamp(track, position: player.progress) },
                isPending: { controller.isBandcampPending(track) },
                wroteAccount: {
                    guard controller.bandcamp.isSignedIn, let albumURL = track.albumURL,
                          let album = controller.albums.cachedAlbum(for: albumURL)
                    else { return false }
                    return !controller.bandcamp.owns(album) && controller.bandcamp.isWishlisted(album)
                }
            )
        case .music:
            guard let player = context.playerService, let song = player.currentTrack else { return nil }
            return DiggerLikeTarget(
                key: "music:\(song.videoId)",
                title: song.title,
                artist: song.artistsDisplay,
                source: .music,
                writesAccount: player.canPerformAccountMutation,
                isLiked: { controller.isMusicLiked(playerService: player) },
                like: { controller.toggleMusicLike(playerService: player) }
            )
        case .video:
            guard let youtube = context.youtubePlayerService, let video = youtube.currentVideo else { return nil }
            let personal = context.playerService?.canPerformAccountMutation ?? false
            return DiggerLikeTarget(
                key: "video:\(video.videoId)",
                title: video.title,
                artist: video.channelName,
                source: .video,
                writesAccount: personal,
                isLiked: { controller.isYouTubeLiked(youtubePlayer: youtube, hasPersonalAccount: personal) },
                like: { controller.toggleYouTubeLike(youtubePlayer: youtube, hasPersonalAccount: personal) }
            )
        case .none:
            return nil
        }
    }

    static func liveChoreModel() async -> String? {
        let client = OllamaClient()
        guard let tags = try? await client.tags(), !tags.models.isEmpty else { return nil }
        if let chosen = DiggerSettings.shared.ollamaModel, tags.models.contains(where: { $0.name == chosen }) {
            return chosen
        }
        return OllamaWire.defaultModel(from: tags) ?? tags.models.first?.name
    }

    static func liveRunChore(_ request: OllamaChatRequest) async throws -> String {
        try await OllamaClient().chat(request).message.content
    }
}
