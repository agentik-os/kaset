import AppKit
import DiggerKit
import Foundation

@MainActor
final class DiggerToolbox {
    static let shared = DiggerToolbox()

    private(set) var client: (any YTMusicClientProtocol)?
    private(set) var context = DiggerContextProvider()
    let log: DiggerActivityLog
    var confirmWishlist: @MainActor (String, String, DiggerOrigin) async -> Bool = { title, artist, origin in
        await DiggerConfirmation.confirmWishlist(title: title, artist: artist, origin: origin)
    }

    var isBandcampSignedIn: @MainActor () -> Bool = { BandcampAccount.shared.isSignedIn }

    var bandcampUnreachableReason: @MainActor () -> String? = { BandcampAccount.shared.unreachableReason }

    var waitForBandcampAccount: @MainActor () async -> Void = { await BandcampAccount.shared.waitUntilReady() }

    var recordWishlistFind: @MainActor (BandcampAlbum) -> Void = {
        DiggingLikeController.shared.rememberBandcampWishlist($0, wishlisted: true)
    }

    var openBandcampPage: @MainActor (URL) -> Bool = { BandcampNavigator.shared.open($0) }

    var fetchBandcampAlbum: @MainActor (URL) async throws -> BandcampAlbum = { try await BandcampClient.shared.album(at: $0, interactive: true) }

    var isBandcampWishlisted: @MainActor (BandcampAlbum) -> Bool = { BandcampAccount.shared.isWishlisted($0) }

    var addToBandcampWishlist: @MainActor (BandcampAlbum) async throws -> Void = { album in
        try await BandcampAccount.shared.setWishlisted(true, album: album)
    }

    var removeFromBandcampWishlist: @MainActor (BandcampAlbum) async throws -> Void = { album in
        guard BandcampAccount.shared.isWishlisted(album) else { return }
        try await BandcampAccount.shared.toggleWishlist(album)
    }

    var fetchBandcampBand: @MainActor (URL) async throws -> BandcampBand = { url in
        try await BandcampClient.shared.band(at: BandcampClient.bandRoot(of: url))
    }

    var isBandcampFollowing: @MainActor (Int64) -> Bool = { BandcampAccount.shared.isFollowing(bandID: $0) }

    var setBandcampFollowing: @MainActor (Int64, URL, Bool) async throws -> Void = { bandID, url, follow in
        guard BandcampAccount.shared.isFollowing(bandID: bandID) != follow else { return }
        try await BandcampAccount.shared.toggleFollow(bandID: bandID, bandURL: url)
    }

    var confirmFollow: @MainActor (String, DiggerOrigin) async -> Bool = { name, origin in
        await DiggerConfirmation.confirmFollow(name: name, origin: origin)
    }

    var showUndo: @MainActor (String, @escaping @MainActor () async throws -> Void) -> Void = { message, undo in
        DiggerToolbox.liveShowUndo(message, undo: undo)
    }

    var autonomy: DiggerAutonomy = .shared

    var makeVersionCheck: @MainActor (VersionCheckRequest) -> VersionCheckModel = { VersionCheckModel(request: $0) }

    var versionCandidate: @MainActor (DiggerToolbox) -> DigCaptureCandidate? = { $0.nowPlayingCandidate() }

    var sceneRepository: SceneRepository = .shared

    var nextNights: NextNightsModel = .shared

    var memoryStore: DiggingMemoryStore = .shared

    var memoryAccess: @MainActor () -> DiggingMemorySettings.AgentAccess = { .current() }

    var likeTarget: @MainActor (DiggerContextProvider) -> DiggerLikeTarget? = { DiggerToolbox.liveLikeTarget($0) }

    var confirmLike: @MainActor (DiggerLikeTarget, DiggerOrigin) async -> Bool = { target, origin in
        await DiggerConfirmation.confirmLike(target, origin: origin)
    }

    var choresOnOllama: @MainActor () -> Bool = { DiggerSettings.shared.choresOnOllama }

    var choreModel: @MainActor () async -> String? = { await DiggerToolbox.liveChoreModel() }

    var runChore: @MainActor (OllamaChatRequest) async throws -> String = { try await DiggerToolbox.liveRunChore($0) }

    private let logger = DiagnosticsLogger.scripting

    init(log: DiggerActivityLog = .shared) {
        self.log = log
    }

    func configure(
        client: any YTMusicClientProtocol,
        playerService: PlayerService,
        youtubePlayerService: YouTubePlayerService,
        arbiter: PlaybackArbiter
    ) {
        self.client = client
        self.context = DiggerContextProvider(
            playerService: playerService,
            youtubePlayerService: youtubePlayerService,
            arbiter: arbiter
        )
    }

    func execute(tool: String, argumentsJSON: String, origin: DiggerOrigin) async -> DiggerToolEnvelope {
        let trimmed = argumentsJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let arguments = try? DiggerJSON(parsing: trimmed.isEmpty ? "{}" : trimmed) else {
            let envelope = DiggerToolEnvelope.failure(
                tool: tool,
                error: DiggerToolError(code: DiggerToolError.Code.invalidJSON, message: "The arguments are not valid JSON.")
            )
            let id = self.log.begin(tool: tool, arguments: .object([:]), origin: origin)
            self.log.finish(id, envelope: envelope)
            return envelope
        }
        return await self.execute(tool: tool, arguments: arguments, origin: origin)
    }

    func execute(tool: String, arguments: DiggerJSON, origin: DiggerOrigin) async -> DiggerToolEnvelope {
        let entryID = self.log.begin(tool: tool, arguments: arguments, origin: origin)
        let envelope: DiggerToolEnvelope
        do {
            let call = try DiggerToolCall.parse(tool: tool, arguments: arguments)
            envelope = try await DiggerActivityLog.$currentEntryID.withValue(entryID) {
                try await self.run(call, origin: origin)
            }
        } catch let error as DiggerToolError {
            envelope = .failure(tool: tool, error: error)
        } catch is CancellationError {
            envelope = .failure(tool: tool, error: DiggerToolError(code: "cancelled", message: "The request was cancelled."))
        } catch {
            envelope = .failure(tool: tool, error: Self.requestError(error))
        }
        self.log.finish(entryID, envelope: envelope)
        if !envelope.ok {
            self.logger.info("DIGGER tool \(tool, privacy: .public) failed: \(envelope.error?.code ?? "", privacy: .public)")
        }
        return envelope
    }

    func offerUndo(_ message: String, undo: @escaping @MainActor () async throws -> Void) {
        let action = DiggerUndoAction(message: message, action: undo)
        let entryID = DiggerActivityLog.currentEntryID
        let log = self.log
        if let entryID {
            log.attachUndo(action, to: entryID)
        }
        self.showUndo(message) {
            try await action.run()
            if let entryID {
                log.markUndone(entryID)
            }
        }
    }

    static func requestError(_ error: any Error) -> DiggerToolError {
        DiggerToolError(code: DiggerToolError.Code.requestFailed, message: error.localizedDescription)
    }

    private func run(_ call: DiggerToolCall, origin: DiggerOrigin) async throws -> DiggerToolEnvelope {
        let tool = call.tool.rawValue
        switch call {
        case .nowPlaying:
            return .success(tool: tool, payload: self.context.nowPlaying())
        case .currentPage:
            return .success(tool: tool, payload: self.context.page())
        case let .bandcampSearch(query, kind, limit):
            return try await .success(tool: tool, payload: self.bandcampSearch(query: query, kind: kind, limit: limit))
        case let .bandcampRelease(url):
            return try await .success(tool: tool, payload: self.bandcampRelease(url))
        case let .bandcampArtist(url, limit):
            return try await .success(tool: tool, payload: self.bandcampArtist(url, limit: limit))
        case let .bandcampSimilar(url):
            return try await .success(tool: tool, payload: self.bandcampSimilar(url))
        case let .bandcampDiscover(tag, format, slice, limit):
            return try await .success(tool: tool, payload: self.bandcampDiscover(tag: tag, format: format, slice: slice, limit: limit))
        case let .findVinyl(artist, title):
            return try await .success(tool: tool, payload: self.findVinyl(artist: artist, title: title))
        case let .musicSearch(query, limit):
            return try await .success(tool: tool, payload: self.musicSearch(query, limit: limit))
        case .versionCheck, .sceneSearch, .sceneArtist, .sceneLabel, .sceneNextNights, .bandcampFollow:
            guard let envelope = try await self.runScenes(call, origin: origin) else {
                throw DiggerToolError.unknownTool(tool)
            }
            return envelope
        case .memorySearch, .memorySave, .crateSuggest, .likeCurrent, .influenceList, .foryouList, .dataChores:
            guard let envelope = try await self.runDigging(call, origin: origin) else {
                throw DiggerToolError.unknownTool(tool)
            }
            return envelope
        default:
            return try await .success(tool: tool, payload: self.runAction(call, origin: origin))
        }
    }

    private func runAction(_ call: DiggerToolCall, origin: DiggerOrigin) async throws -> DiggerActionResult {
        switch call {
        case let .playBandcamp(url, track):
            return try await self.playBandcamp(url, track: track)
        case let .openBandcamp(url):
            guard self.openBandcampPage(url) else {
                throw DiggerToolError(
                    code: DiggerToolError.Code.bandcampHidden,
                    message: "Bandcamp is hidden in Kaset's App Mode settings, so Kaset can't show this page."
                )
            }
            return DiggerActionResult(status: "opened", url: url.absoluteString)
        case let .playMusic(videoIDs, startingAt):
            return try self.playMusic(videoIDs, startingAt: startingAt)
        case let .queueMusic(videoIDs, next):
            return try self.queueMusic(videoIDs, next: next)
        case let .playback(action):
            return try await self.playback(action)
        case let .openWhereToBuy(artist, title):
            let query = try self.vinylQuery(artist: artist, title: title)
            NSApp.activate()
            VinylFinderPresenter.shared.present(query)
            return DiggerActionResult(status: "opened", title: query.title, artist: query.artist)
        case let .bandcampWishlistAdd(url):
            return try await self.wishlistAdd(url, origin: origin)
        default:
            throw DiggerToolError.unknownTool(call.tool.rawValue)
        }
    }

    private var playerService: PlayerService? {
        self.context.playerService
    }

    private func musicPlayer() throws(DiggerToolError) -> PlayerService {
        guard SettingsManager.shared.appExperience.includesMusic else {
            throw DiggerToolError(
                code: DiggerToolError.Code.musicDisabled,
                message: "YouTube Music is turned off in Kaset's App Mode settings."
            )
        }
        guard let player = self.playerService else {
            throw DiggerToolError(code: DiggerToolError.Code.notConfigured, message: "Kaset is still starting. Try again in a moment.")
        }
        return player
    }

    private func musicSearch(_ query: String, limit: Int) async throws -> DiggerSongList {
        guard SettingsManager.shared.appExperience.includesMusic else {
            throw DiggerToolError(code: DiggerToolError.Code.musicDisabled, message: "YouTube Music is turned off in Kaset's App Mode settings.")
        }
        guard let client = self.client else {
            throw DiggerToolError(code: DiggerToolError.Code.notConfigured, message: "Kaset is still starting. Try again in a moment.")
        }
        let songs = try await client.searchSongs(query: query)
        return DiggerSongList(query: query, songs: songs.prefix(limit).map { song in
            DiggerSong(
                videoId: song.videoId,
                title: song.title,
                artist: song.artistsDisplay,
                album: song.album?.title,
                duration: song.duration
            )
        })
    }

    private func playMusic(_ videoIDs: [String], startingAt: Int) throws -> DiggerActionResult {
        let player = try self.musicPlayer()
        guard let installed = player.installQueue(
            videoIDs.map(Song.placeholder(videoId:)),
            startingAt: startingAt - 1,
            deferringSmartShuffleFill: false,
            intent: player.beginMusicPlaybackIntent()
        ) else {
            throw DiggerToolError(code: DiggerToolError.Code.requestFailed, message: "Kaset could not start these songs.")
        }
        Task {
            guard SettingsManager.shared.appExperience.includesMusic else { return }
            await player.startInstalledQueue(installed)
        }
        return DiggerActionResult(status: "playing", message: "\(videoIDs.count) songs")
    }

    private func queueMusic(_ videoIDs: [String], next: Bool) throws -> DiggerActionResult {
        let player = try self.musicPlayer()
        let songs = videoIDs.map(Song.placeholder(videoId:))
        if next {
            player.insertNextInQueue(songs)
        } else {
            player.appendToQueue(songs)
        }
        return DiggerActionResult(status: "queued", message: next ? "next" : "end")
    }

    private func playback(_ action: DiggerPlaybackAction) async throws -> DiggerActionResult {
        let arbiter = self.context.arbiter
        if arbiter?.activeSource == .bandcamp {
            Self.bandcampPlayback(action)
            return DiggerActionResult(status: "done", message: "\(action.rawValue) on bandcamp")
        }
        if arbiter?.routesMediaKeysToVideo == true, let youtube = self.context.youtubePlayerService {
            await Self.videoPlayback(action, youtube)
            return DiggerActionResult(status: "done", message: "\(action.rawValue) on video")
        }
        let player = try self.musicPlayer()
        switch action {
        case .play: await player.resume()
        case .pause: await player.pause()
        case .toggle: await player.playPause()
        case .next: await player.next()
        case .previous: await player.previous()
        }
        return DiggerActionResult(status: "done", message: "\(action.rawValue) on music")
    }

    private static func bandcampPlayback(_ action: DiggerPlaybackAction) {
        let player = BandcampPlayerService.shared
        switch action {
        case .play: player.resume()
        case .pause: player.pause()
        case .toggle: player.playPause()
        case .next: player.next()
        case .previous: player.previous()
        }
    }

    private static func videoPlayback(_ action: DiggerPlaybackAction, _ youtube: YouTubePlayerService) async {
        switch action {
        case .play: youtube.resume()
        case .pause: youtube.pause()
        case .toggle: youtube.playPause()
        case .next: await youtube.skipForward()
        case .previous: youtube.skipBackward()
        }
    }

    private func wishlistAdd(_ url: URL, origin: DiggerOrigin) async throws -> DiggerActionResult {
        await self.waitForBandcampAccount()
        if let reason = self.bandcampUnreachableReason() {
            return DiggerActionResult(
                status: DiggerActionResult.WishlistStatus.unreachable,
                message: "Bandcamp is unreachable: \(reason)",
                url: url.absoluteString
            )
        }
        guard self.isBandcampSignedIn() else {
            return DiggerActionResult(
                status: DiggerActionResult.WishlistStatus.notSignedIn,
                message: "Sign in to Bandcamp in Kaset first.",
                url: url.absoluteString
            )
        }
        let album = try await self.fetchBandcampAlbum(url)
        if self.isBandcampWishlisted(album) {
            return DiggerActionResult(
                status: DiggerActionResult.WishlistStatus.alreadyWishlisted,
                title: album.title,
                artist: album.artist,
                url: album.url.absoluteString
            )
        }
        let approval = await self.autonomy.approve(.wishlist, origin: origin) {
            await self.confirmWishlist(album.title, album.artist, origin)
        }
        guard approval != .declined else {
            return DiggerActionResult(
                status: DiggerActionResult.WishlistStatus.declined,
                message: "The user said no.",
                title: album.title,
                artist: album.artist,
                url: album.url.absoluteString
            )
        }
        guard !self.isBandcampWishlisted(album) else {
            self.refund(approval, .wishlist)
            return DiggerActionResult(
                status: DiggerActionResult.WishlistStatus.alreadyWishlisted,
                title: album.title,
                artist: album.artist,
                url: album.url.absoluteString
            )
        }
        do {
            try await self.addToBandcampWishlist(album)
        } catch {
            self.refund(approval, .wishlist)
            throw error
        }
        self.recordWishlistFind(album)
        if approval.isAutonomous {
            let remove = self.removeFromBandcampWishlist
            self.offerUndo(String(localized: "DIGGER added “\(album.title)” to your Bandcamp wishlist")) {
                try await remove(album)
            }
        }
        return DiggerActionResult(
            status: DiggerActionResult.WishlistStatus.added,
            message: self.autonomyNote(approval, .wishlist),
            title: album.title,
            artist: album.artist,
            url: album.url.absoluteString
        )
    }

    func vinylQuery(artist: String?, title: String?) throws(DiggerToolError) -> VinylQuery {
        let query: VinylQuery? = if artist == nil, title == nil {
            self.context.vinylQuery()
        } else {
            VinylQuery(artist: artist ?? "", title: title ?? "")
        }
        guard let query, !query.isEmpty else {
            throw DiggerToolError(
                code: DiggerToolError.Code.nothingPlaying,
                message: "Nothing is playing. Give an artist and a title."
            )
        }
        return query
    }
}
