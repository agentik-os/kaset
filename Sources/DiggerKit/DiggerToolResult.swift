import Foundation

public struct DiggerToolError: Error, Codable, Hashable, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    public static func unknownTool(_ name: String) -> Self {
        Self(code: Code.unknownTool, message: "Unknown tool \"\(name)\". Run kasetctl tools to list them.")
    }

    public static func missingArgument(_ key: String) -> Self {
        Self(code: Code.missingArgument, message: "Missing required argument \"\(key)\".")
    }

    public static func invalidArgument(_ key: String, _ reason: String) -> Self {
        Self(code: Code.invalidArgument, message: "Invalid argument \"\(key)\": \(reason)")
    }

    public static func notBandcampURL(_ value: String) -> Self {
        Self(
            code: Code.notBandcampURL,
            message: "\"\(value)\" is not an https Bandcamp URL. Use an address on bandcamp.com or a *.bandcamp.com subdomain."
        )
    }

    public enum Code {
        public static let unknownTool = "unknown_tool"
        public static let missingArgument = "missing_argument"
        public static let invalidArgument = "invalid_argument"
        public static let invalidJSON = "invalid_json"
        public static let notBandcampURL = "not_bandcamp_url"
        public static let musicDisabled = "music_disabled"
        public static let bandcampHidden = "bandcamp_hidden"
        public static let notConfigured = "not_configured"
        public static let nothingPlaying = "nothing_playing"
        public static let notFound = "not_found"
        public static let requestFailed = "request_failed"
        public static let kasetNotRunning = "kaset_not_running"
        public static let automationDenied = "automation_denied"
        public static let timeout = "timeout"
        public static let badReply = "bad_reply"
        public static let usage = "usage"
        public static let memoryDisabled = "memory_disabled"
        public static let suggestionsDisabled = "suggestions_disabled"
        public static let readOnly = "read_only"
        public static let notSignedIn = "not_signed_in"
    }
}

public struct DiggerToolEnvelope: Codable, Hashable, Sendable {
    public let ok: Bool
    public let tool: String
    public let result: DiggerJSON?
    public let error: DiggerToolError?

    public init(ok: Bool, tool: String, result: DiggerJSON?, error: DiggerToolError?) {
        self.ok = ok
        self.tool = tool
        self.result = result
        self.error = error
    }

    public static func success(tool: String, result: DiggerJSON) -> Self {
        Self(ok: true, tool: tool, result: result, error: nil)
    }

    public static func success(tool: String, payload: some Encodable) -> Self {
        do {
            return try Self(ok: true, tool: tool, result: DiggerJSON(encoding: payload), error: nil)
        } catch {
            return .failure(tool: tool, error: DiggerToolError(code: DiggerToolError.Code.badReply, message: "Could not encode the result."))
        }
    }

    public static func failure(tool: String, error: DiggerToolError) -> Self {
        Self(ok: false, tool: tool, result: nil, error: error)
    }

    public var jsonString: String {
        let encoder = DiggerJSON.encoder(sorted: true)
        guard let data = try? encoder.encode(self) else {
            return #"{"ok":false,"tool":"","error":{"code":"bad_reply","message":"Could not encode the result."}}"#
        }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    public var prettyJSONString: String {
        let encoder = DiggerJSON.encoder(sorted: true)
        encoder.outputFormatting.insert(.prettyPrinted)
        guard let data = try? encoder.encode(self) else { return self.jsonString }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    public init(jsonString: String) throws {
        self = try JSONDecoder().decode(Self.self, from: Data(jsonString.utf8))
    }
}

public enum DiggerReleaseKind: String, Codable, Hashable, Sendable {
    case album
    case track
    case artist
    case label
    case fan
}

public struct DiggerRelease: Codable, Hashable, Sendable {
    public var kind: DiggerReleaseKind
    public var title: String
    public var artist: String?
    public var url: String
    public var artURL: String?
    public var subtitle: String?
    public var format: String?
    public var supportersText: String?
    public var comment: String?
    public var occurrences: Int?

    public init(
        kind: DiggerReleaseKind,
        title: String,
        artist: String? = nil,
        url: String,
        artURL: String? = nil,
        subtitle: String? = nil,
        format: String? = nil,
        supportersText: String? = nil,
        comment: String? = nil,
        occurrences: Int? = nil
    ) {
        self.kind = kind
        self.title = title
        self.artist = artist
        self.url = url
        self.artURL = artURL
        self.subtitle = subtitle
        self.format = format
        self.supportersText = supportersText
        self.comment = comment
        self.occurrences = occurrences
    }
}

public struct DiggerReleaseList: Codable, Hashable, Sendable {
    public var query: String?
    public var releases: [DiggerRelease]

    public init(query: String? = nil, releases: [DiggerRelease]) {
        self.query = query
        self.releases = releases
    }
}

public struct DiggerReleaseDetail: Codable, Hashable, Sendable {
    public struct Track: Codable, Hashable, Sendable {
        public var number: Int?
        public var title: String
        public var duration: Double
        public var streamable: Bool

        public init(number: Int?, title: String, duration: Double, streamable: Bool) {
            self.number = number
            self.title = title
            self.duration = duration
            self.streamable = streamable
        }
    }

    public struct Format: Codable, Hashable, Sendable {
        public var name: String
        public var price: String?
        public var soldOut: Bool

        public init(name: String, price: String?, soldOut: Bool) {
            self.name = name
            self.price = price
            self.soldOut = soldOut
        }
    }

    public var title: String
    public var artist: String
    public var url: String
    public var artURL: String?
    public var releaseDate: String?
    public var tags: [String]
    public var tracks: [Track]
    public var formats: [Format]
    public var digitalPrice: String?
    public var artistURL: String?

    public init(
        title: String,
        artist: String,
        url: String,
        artURL: String?,
        releaseDate: String?,
        tags: [String],
        tracks: [Track],
        formats: [Format],
        digitalPrice: String?,
        artistURL: String?
    ) {
        self.title = title
        self.artist = artist
        self.url = url
        self.artURL = artURL
        self.releaseDate = releaseDate
        self.tags = tags
        self.tracks = tracks
        self.formats = formats
        self.digitalPrice = digitalPrice
        self.artistURL = artistURL
    }
}

public struct DiggerArtist: Codable, Hashable, Sendable {
    public var name: String
    public var url: String
    public var imageURL: String?
    public var location: String?
    public var releases: [DiggerRelease]

    public init(name: String, url: String, imageURL: String?, location: String?, releases: [DiggerRelease]) {
        self.name = name
        self.url = url
        self.imageURL = imageURL
        self.location = location
        self.releases = releases
    }
}

public struct DiggerSimilar: Codable, Hashable, Sendable {
    public var seed: String
    public var releases: [DiggerRelease]
    public var artistsAndLabels: [DiggerRelease]

    public init(seed: String, releases: [DiggerRelease], artistsAndLabels: [DiggerRelease]) {
        self.seed = seed
        self.releases = releases
        self.artistsAndLabels = artistsAndLabels
    }
}

public struct DiggerVinyl: Codable, Hashable, Sendable {
    public struct Query: Codable, Hashable, Sendable {
        public var artist: String
        public var title: String

        public init(artist: String, title: String) {
            self.artist = artist
            self.title = title
        }
    }

    public struct Pressing: Codable, Hashable, Sendable {
        public var id: Int
        public var title: String
        public var year: String?
        public var country: String?
        public var labels: [String]
        public var catalogNumber: String?
        public var formats: [String]
        public var lowestPrice: Double?
        public var currency: String?
        public var forSale: Int?
        public var url: String
        public var marketplaceURL: String?

        public init(
            id: Int,
            title: String,
            year: String?,
            country: String?,
            labels: [String],
            catalogNumber: String?,
            formats: [String],
            lowestPrice: Double?,
            currency: String?,
            forSale: Int?,
            url: String,
            marketplaceURL: String?
        ) {
            self.id = id
            self.title = title
            self.year = year
            self.country = country
            self.labels = labels
            self.catalogNumber = catalogNumber
            self.formats = formats
            self.lowestPrice = lowestPrice
            self.currency = currency
            self.forSale = forSale
            self.url = url
            self.marketplaceURL = marketplaceURL
        }
    }

    public struct Discogs: Codable, Hashable, Sendable {
        public var available: Bool
        public var error: String?
        public var pressings: [Pressing]

        public init(available: Bool, error: String?, pressings: [Pressing]) {
            self.available = available
            self.error = error
            self.pressings = pressings
        }
    }

    public enum ShopStatus: String, Codable, Hashable, Sendable {
        case offers
        case noMatch = "no_match"
        case linkOnly = "link_only"
    }

    public struct Offer: Codable, Hashable, Sendable {
        public var title: String
        public var artist: String?
        public var label: String?
        public var catalogNumber: String?
        public var format: String?
        public var price: String?
        public var inStock: Bool?
        public var url: String

        public init(
            title: String,
            artist: String?,
            label: String?,
            catalogNumber: String?,
            format: String?,
            price: String?,
            inStock: Bool?,
            url: String
        ) {
            self.title = title
            self.artist = artist
            self.label = label
            self.catalogNumber = catalogNumber
            self.format = format
            self.price = price
            self.inStock = inStock
            self.url = url
        }
    }

    public struct Shop: Codable, Hashable, Sendable {
        public var shop: String
        public var city: String
        public var status: ShopStatus
        public var offers: [Offer]
        public var searchURL: String?

        public init(shop: String, city: String, status: ShopStatus, offers: [Offer], searchURL: String?) {
            self.shop = shop
            self.city = city
            self.status = status
            self.offers = offers
            self.searchURL = searchURL
        }
    }

    public struct DigitalStore: Codable, Hashable, Sendable {
        public var store: String
        public var searchURL: String

        public init(store: String, searchURL: String) {
            self.store = store
            self.searchURL = searchURL
        }
    }

    public var query: Query
    public var discogs: Discogs
    public var shops: [Shop]
    public var digital: [DigitalStore]

    public init(query: Query, discogs: Discogs, shops: [Shop], digital: [DigitalStore]) {
        self.query = query
        self.discogs = discogs
        self.shops = shops
        self.digital = digital
    }
}

public struct DiggerSong: Codable, Hashable, Sendable {
    public var videoId: String
    public var title: String
    public var artist: String
    public var album: String?
    public var duration: Double?

    public init(videoId: String, title: String, artist: String, album: String?, duration: Double?) {
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }
}

public struct DiggerSongList: Codable, Hashable, Sendable {
    public var query: String
    public var songs: [DiggerSong]

    public init(query: String, songs: [DiggerSong]) {
        self.query = query
        self.songs = songs
    }
}

public enum DiggerPlaybackSource: String, Codable, Hashable, Sendable {
    case music
    case video
    case bandcamp
    case none
}

public struct DiggerNowPlaying: Codable, Hashable, Sendable {
    public var source: DiggerPlaybackSource
    public var isPlaying: Bool
    public var title: String?
    public var artist: String?
    public var album: String?
    public var url: String?
    public var videoId: String?
    public var position: Double?
    public var duration: Double?

    public init(
        source: DiggerPlaybackSource,
        isPlaying: Bool,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        url: String? = nil,
        videoId: String? = nil,
        position: Double? = nil,
        duration: Double? = nil
    ) {
        self.source = source
        self.isPlaying = isPlaying
        self.title = title
        self.artist = artist
        self.album = album
        self.url = url
        self.videoId = videoId
        self.position = position
        self.duration = duration
    }

    public static let nothing = Self(source: .none, isPlaying: false)
}

public struct DiggerPage: Codable, Hashable, Sendable {
    public var source: String
    public var section: String?
    public var bandcampURL: String?
    public var title: String?

    public init(source: String, section: String? = nil, bandcampURL: String? = nil, title: String? = nil) {
        self.source = source
        self.section = section
        self.bandcampURL = bandcampURL
        self.title = title
    }
}

public struct DiggerActionResult: Codable, Hashable, Sendable {
    public var status: String
    public var message: String?
    public var title: String?
    public var artist: String?
    public var url: String?

    public init(status: String, message: String? = nil, title: String? = nil, artist: String? = nil, url: String? = nil) {
        self.status = status
        self.message = message
        self.title = title
        self.artist = artist
        self.url = url
    }

    public enum WishlistStatus {
        public static let added = "added"
        public static let alreadyWishlisted = "already_wishlisted"
        public static let declined = "declined"
        public static let notSignedIn = "not_signed_in"
        public static let unreachable = "unreachable"
    }
}

public enum DiggerToolPayload: Hashable, Sendable {
    case releases(DiggerReleaseList)
    case releaseDetail(DiggerReleaseDetail)
    case artist(DiggerArtist)
    case similar(DiggerSimilar)
    case vinyl(DiggerVinyl)
    case songs(DiggerSongList)
    case nowPlaying(DiggerNowPlaying)
    case page(DiggerPage)
    case action(DiggerActionResult)
    case memory(DiggerMemoryResults)
    case memoryWrite(DiggerMemoryWrite)
    case influence(DiggerInfluenceList)
    case forYou(DiggerForYouList)
    case chores(DiggerChoreResult)
    case versions(DiggerVersionCheck)
    case sceneSearch(DiggerSceneSearch)
    case sceneArtist(DiggerSceneArtistPage)
    case sceneLabel(DiggerSceneLabelPage)
    case sceneNights(DiggerSceneNights)

    public init?(tool: DiggerTool, result: DiggerJSON) {
        do {
            switch tool {
            case .bandcampSearch, .bandcampDiscover:
                self = try .releases(result.decode(DiggerReleaseList.self))
            case .bandcampRelease:
                self = try .releaseDetail(result.decode(DiggerReleaseDetail.self))
            case .bandcampArtist:
                self = try .artist(result.decode(DiggerArtist.self))
            case .bandcampSimilar:
                self = try .similar(result.decode(DiggerSimilar.self))
            case .findVinyl:
                self = try .vinyl(result.decode(DiggerVinyl.self))
            case .musicSearch:
                self = try .songs(result.decode(DiggerSongList.self))
            case .nowPlaying:
                self = try .nowPlaying(result.decode(DiggerNowPlaying.self))
            case .currentPage:
                self = try .page(result.decode(DiggerPage.self))
            case .playBandcamp, .openBandcamp, .playMusic, .queueMusic, .playback, .openWhereToBuy, .bandcampWishlistAdd, .likeCurrent, .bandcampFollow:
                self = try .action(result.decode(DiggerActionResult.self))
            case .memorySearch, .memorySave, .crateSuggest, .influenceList, .foryouList, .dataChores:
                self = try Self.digging(tool: tool, result: result)
            case .versionCheck, .sceneSearch, .sceneArtist, .sceneLabel, .sceneNextNights:
                self = try Self.scene(tool: tool, result: result)
            }
        } catch {
            return nil
        }
    }

    private static func digging(tool: DiggerTool, result: DiggerJSON) throws -> DiggerToolPayload {
        switch tool {
        case .memorySearch: try .memory(result.decode(DiggerMemoryResults.self))
        case .memorySave, .crateSuggest: try .memoryWrite(result.decode(DiggerMemoryWrite.self))
        case .influenceList: try .influence(result.decode(DiggerInfluenceList.self))
        case .foryouList: try .forYou(result.decode(DiggerForYouList.self))
        default: try .chores(result.decode(DiggerChoreResult.self))
        }
    }

    private static func scene(tool: DiggerTool, result: DiggerJSON) throws -> DiggerToolPayload {
        switch tool {
        case .versionCheck: try .versions(result.decode(DiggerVersionCheck.self))
        case .sceneSearch: try .sceneSearch(result.decode(DiggerSceneSearch.self))
        case .sceneArtist: try .sceneArtist(result.decode(DiggerSceneArtistPage.self))
        case .sceneLabel: try .sceneLabel(result.decode(DiggerSceneLabelPage.self))
        default: try .sceneNights(result.decode(DiggerSceneNights.self))
        }
    }
}
