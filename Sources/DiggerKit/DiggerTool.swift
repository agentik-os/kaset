import Foundation

public enum DiggerTool: String, CaseIterable, Sendable {
    case nowPlaying = "now_playing"
    case currentPage = "current_page"
    case bandcampSearch = "bandcamp_search"
    case bandcampRelease = "bandcamp_release"
    case bandcampArtist = "bandcamp_artist"
    case bandcampSimilar = "bandcamp_similar"
    case bandcampDiscover = "bandcamp_discover"
    case findVinyl = "find_vinyl"
    case musicSearch = "music_search"
    case playBandcamp = "play_bandcamp"
    case openBandcamp = "open_bandcamp"
    case playMusic = "play_music"
    case queueMusic = "queue_music"
    case playback
    case openWhereToBuy = "open_where_to_buy"
    case bandcampWishlistAdd = "bandcamp_wishlist_add"

    public static let maxResults = 25
    public static let maxVideoIDs = 50

    public var isMutating: Bool {
        self == .bandcampWishlistAdd
    }

    public var defaultTimeout: TimeInterval {
        switch self {
        case .findVinyl, .bandcampSimilar: 120
        case .bandcampWishlistAdd: 300
        default: 60
        }
    }

    public var description: String {
        switch self {
        case .nowPlaying:
            "What Kaset is playing right now: the active source (music, video, bandcamp or none) and the current item."
        case .currentPage:
            "What Kaset shows right now: the visible source and section, and the Bandcamp page URL and title if a Bandcamp page is open."
        case .bandcampSearch:
            "Search Bandcamp for albums, tracks, artists or labels. Returns releases with their Bandcamp URLs."
        case .bandcampRelease:
            "Details of a Bandcamp album or track page: tracks, tags, release date, formats and prices."
        case .bandcampArtist:
            "A Bandcamp artist or label page and its releases."
        case .bandcampSimilar:
            "Releases Bandcamp recommends next to a release, plus similar artists and labels. Defaults to the playing Bandcamp release, then the open Bandcamp album page."
        case .bandcampDiscover:
            "Bandcamp Discover: best-selling or new releases, optionally for a tag (genre) and a physical format."
        case .findVinyl:
            "Where to buy a record: Discogs vinyl pressings and prices, record shop offers, shop search links and digital store links. Defaults to the current track."
        case .musicSearch:
            "Search YouTube Music for songs. Returns songs with their videoId."
        case .playBandcamp:
            "Play a Bandcamp album or track in Kaset's Bandcamp player, optionally starting at a 1-based track number."
        case .openBandcamp:
            "Show a Bandcamp album, track, artist, label or fan page in Kaset."
        case .playMusic:
            "Replace the YouTube Music queue with these videoIds and start playing."
        case .queueMusic:
            "Add videoIds to the YouTube Music queue, at the end or right after the current track."
        case .playback:
            "Control playback of the active source: play, pause, toggle, next or previous."
        case .openWhereToBuy:
            "Open Kaset's Where to buy sheet for a record. Defaults to the current track."
        case .bandcampWishlistAdd:
            "Ask the user to add a Bandcamp release to their wishlist. Kaset always shows a confirmation first; the result status is added, already_wishlisted, declined, not_signed_in or unreachable."
        }
    }

    public var parameters: DiggerJSON {
        switch self {
        case .nowPlaying, .currentPage:
            Self.schema([:])
        case .bandcampSearch:
            Self.schema([
                "query": Self.string("Words to search for."),
                "kind": Self.enumeration(DiggerSearchKind.allCases.map(\.rawValue), default: "any", "Kind of result."),
                "limit": Self.integer(default: 10, maximum: 25),
            ], required: ["query"])
        case .bandcampRelease:
            Self.schema(["url": Self.url("A Bandcamp album or track URL.")], required: ["url"])
        case .bandcampArtist:
            Self.schema([
                "url": Self.url("A Bandcamp artist or label URL."),
                "limit": Self.integer(default: 25, maximum: 25),
            ], required: ["url"])
        case .bandcampSimilar:
            Self.schema(["url": Self.url("A Bandcamp release URL. Omit to use the playing release or the open album page.")])
        case .bandcampDiscover:
            Self.schema([
                "tag": Self.string("A Bandcamp tag such as techno or dub."),
                "format": Self.enumeration(DiggerDiscoverFormat.allCases.map(\.rawValue), default: "all", "Physical format."),
                "slice": Self.enumeration(DiggerDiscoverSlice.allCases.map(\.rawValue), default: "top", "top is best-selling, new is new arrivals."),
                "limit": Self.integer(default: 20, maximum: 25),
            ])
        case .findVinyl, .openWhereToBuy:
            Self.schema([
                "artist": Self.string("Artist name. Defaults to the current track's artist."),
                "title": Self.string("Release or track title. Defaults to the current track."),
            ])
        case .musicSearch:
            Self.schema([
                "query": Self.string("Words to search for."),
                "limit": Self.integer(default: 10, maximum: 25),
            ], required: ["query"])
        case .playBandcamp:
            Self.schema([
                "url": Self.url("A Bandcamp album or track URL."),
                "track": ["type": "integer", "minimum": 1, "description": "1-based track number to start with."],
            ], required: ["url"])
        case .openBandcamp:
            Self.schema(["url": Self.url("A Bandcamp album, track, artist, label or fan URL.")], required: ["url"])
        case .playMusic:
            Self.schema([
                "videoIds": Self.videoIDs,
                "startingAt": ["type": "integer", "minimum": 1, "default": 1, "description": "1-based index to start with."],
            ], required: ["videoIds"])
        case .queueMusic:
            Self.schema([
                "videoIds": Self.videoIDs,
                "next": ["type": "boolean", "default": false, "description": "Insert after the current track instead of at the end."],
            ], required: ["videoIds"])
        case .playback:
            Self.schema([
                "action": Self.enumeration(DiggerPlaybackAction.allCases.map(\.rawValue), default: nil, "What to do."),
            ], required: ["action"])
        case .bandcampWishlistAdd:
            Self.schema(["url": Self.url("A Bandcamp album or track URL.")], required: ["url"])
        }
    }

    public var requiredKeys: [String] {
        self.parameters["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    public var definition: DiggerJSON {
        [
            "name": .string(self.rawValue),
            "description": .string(self.description),
            "parameters": self.parameters,
            "mutating": .bool(self.isMutating),
        ]
    }

    public static func schemasJSON() -> DiggerJSON {
        .object(["tools": .array(allCases.map(\.definition))])
    }

    private static func schema(_ properties: [String: DiggerJSON], required: [String] = []) -> DiggerJSON {
        var object: [String: DiggerJSON] = [
            "type": "object",
            "properties": .object(properties),
            "additionalProperties": false,
        ]
        if !required.isEmpty {
            object["required"] = .array(required.map(DiggerJSON.string))
        }
        return .object(object)
    }

    private static func string(_ description: String) -> DiggerJSON {
        ["type": "string", "description": .string(description)]
    }

    private static func url(_ description: String) -> DiggerJSON {
        ["type": "string", "format": "uri", "description": .string(description)]
    }

    private static func integer(default value: Int, maximum: Int) -> DiggerJSON {
        ["type": "integer", "minimum": 1, "maximum": .number(Double(maximum)), "default": .number(Double(value))]
    }

    private static func enumeration(_ values: [String], default value: String?, _ description: String) -> DiggerJSON {
        var object: [String: DiggerJSON] = [
            "type": "string",
            "enum": .array(values.map(DiggerJSON.string)),
            "description": .string(description),
        ]
        if let value {
            object["default"] = .string(value)
        }
        return .object(object)
    }

    private static var videoIDs: DiggerJSON {
        [
            "type": "array",
            "items": ["type": "string", "pattern": "^[A-Za-z0-9_-]+$"],
            "minItems": 1,
            "maxItems": .number(Double(maxVideoIDs)),
            "description": "YouTube Music videoIds returned by music_search.",
        ]
    }
}
