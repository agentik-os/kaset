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
    case memorySearch = "memory_search"
    case memorySave = "memory_save"
    case crateSuggest = "crate_suggest"
    case likeCurrent = "like_current"
    case influenceList = "influence_list"
    case foryouList = "foryou_list"
    case dataChores = "data_chores"
    case versionCheck = "version_check"
    case sceneSearch = "scene_search"
    case sceneArtist = "scene_artist"
    case sceneLabel = "scene_label"
    case sceneNextNights = "scene_next_nights"
    case bandcampFollow = "bandcamp_follow"

    public static let maxResults = 25
    public static let maxDiggingResults = 50
    public static let maxVideoIDs = 50

    public var writeScope: DiggerWriteScope {
        switch self {
        case .bandcampWishlistAdd, .likeCurrent, .bandcampFollow: .account
        case .memorySave, .crateSuggest: .local
        default: .none
        }
    }

    public var isMutating: Bool {
        self.writeScope != .none
    }

    public var requiresConfirmation: Bool {
        self.writeScope == .account
    }

    public var defaultTimeout: TimeInterval {
        switch self {
        case .findVinyl, .bandcampSimilar: 120
        case .influenceList, .foryouList, .versionCheck, .sceneNextNights: 180
        case .sceneSearch, .sceneArtist, .sceneLabel: 120
        case .bandcampWishlistAdd, .likeCurrent, .bandcampFollow, .dataChores: 300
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
            "Add a Bandcamp release to the user's wishlist. Within the daily quota the user allowed, Kaset adds it on its own and shows an Undo toast; otherwise it asks for confirmation first. The result status is added, already_wishlisted, declined, not_signed_in or unreachable."
        case .memorySearch:
            "Search the user's digging memory: saved finds (tracks, releases, mix moments) and crates. Private why notes are left out unless the user allows them."
        case .memorySave:
            "Save a find to the digging memory with your reason and source, or add a DIGGER note to an existing find (find_id). Local and reversible; it never changes liked, verdict, owned or the user's notes."
        case .crateSuggest:
            "Suggest finds for a crate, or a new crate. The user accepts or dismisses each suggestion in Kaset."
        case .likeCurrent:
            "Like (♥) what is playing: Bandcamp adds the release to the wishlist, YouTube Music and YouTube add a like. Within the daily quota the user allowed, Kaset likes it on its own and shows an Undo toast; otherwise it asks for confirmation first. The result status is liked, already_liked, declined, saved_to_memory or pending."
        case .influenceList:
            "Influence: new and upcoming releases from the Bandcamp artists and labels the user follows, and influences worth following, each with the evidence."
        case .foryouList:
            "For you: Bandcamp picks for the user, each with the reason and the source it came from."
        case .dataChores:
            "Data chores on the user's own lists (memory, influence or for you): rank for a goal, find duplicates, summarise tags or write a short summary. Runs on the local Ollama model when it is available, otherwise with built-in rules."
        default:
            self.sceneDescription
        }
    }

    private var sceneDescription: String {
        switch self {
        case .versionCheck:
            "Which record carries this exact version (mix, edit, remaster)? Checks Discogs releases and pressings and says which ones carry it, with the evidence. Defaults to the current track. Needs a Discogs token in Kaset."
        case .sceneSearch:
            "Search the scenes explorer for artists, labels, venues and promoters across MusicBrainz, Discogs, Bandcamp and, when the user turned it on, Resident Advisor."
        case .sceneArtist:
            "An artist in the scenes explorer: labels, upcoming and past events with their sources, artists close in the scene, and similar artists and labels with reasons."
        case .sceneLabel:
            "A label in the scenes explorer: Discogs profile and releases, roster, label showcases, and similar labels and artists with reasons."
        case .sceneNextNights:
            "Next nights: upcoming club nights and festivals near the user's home places where artists they follow or dig play, each with the reason."
        case .bandcampFollow:
            "Follow a Bandcamp artist or label (a release URL follows its artist or label). Within the daily quota the user allowed, Kaset follows on its own and shows an Undo toast; otherwise it asks for confirmation first. The result status is followed, already_following, declined or not_signed_in."
        default:
            ""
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
        case .bandcampFollow:
            Self.schema(["url": Self.url("A Bandcamp artist, label, album or track URL.")], required: ["url"])
        case .versionCheck, .sceneSearch, .sceneArtist, .sceneLabel, .sceneNextNights:
            self.sceneParameters
        default:
            self.diggingParameters
        }
    }

    private var diggingParameters: DiggerJSON {
        switch self {
        case .memorySearch:
            Self.schema([
                "query": Self.string("Words to look for in titles, artists, labels and tags. Omit to list."),
                "status": Self.enumeration(DiggerMemoryStatus.allCases.map(\.rawValue), default: "all", "Which finds."),
                "use": Self.enumeration(DiggerMemoryUse.allCases.map(\.rawValue), default: nil, "Only finds tagged with this DJ use."),
                "crate_id": Self.string("Only finds in this crate (an id from memory_search)."),
                "include_crates": ["type": "boolean", "default": true, "description": "Also list the crates."],
                "limit": Self.integer(default: 20, maximum: Self.maxDiggingResults),
            ])
        case .memorySave:
            Self.schema([
                "find_id": Self.string("Add a DIGGER note to this existing find instead of saving a new one."),
                "from_now_playing": ["type": "boolean", "default": false, "description": "Save what is playing now."],
                "url": Self.url("A Bandcamp, YouTube, YouTube Music or Discogs URL a tool returned."),
                "video_id": Self.string("A YouTube Music videoId a tool returned."),
                "artist": Self.string("Artist, when saving from a URL or videoId."),
                "title": Self.string("Title, when saving from a URL or videoId."),
                "version": Self.string("Version or mix name."),
                "reason": Self.boundedString("Why this is worth keeping, in one or two sentences.", maximum: 500),
                "source": Self.boundedString("Where you found it (tool and seed).", maximum: 300),
            ], required: ["reason", "source"])
        case .crateSuggest:
            Self.schema([
                "crate_id": Self.string("An existing crate id from memory_search."),
                "new_crate_name": Self.string("Name of a new crate to suggest instead."),
                "find_ids": [
                    "type": "array",
                    "items": ["type": "string"],
                    "minItems": 1,
                    "maxItems": .number(Double(DiggerCrateSuggestion.maxFinds)),
                    "description": "Find ids from memory_search.",
                ],
                "reason": Self.boundedString("Why these finds belong together.", maximum: 500),
                "source": Self.boundedString("What the suggestion is based on.", maximum: 300),
            ], required: ["find_ids", "reason", "source"])
        case .likeCurrent:
            Self.schema([:])
        case .influenceList:
            Self.schema([
                "section": Self.enumeration(DiggerInfluenceSection.allCases.map(\.rawValue), default: "all", "New releases, influences to follow, or both."),
                "unheard_only": ["type": "boolean", "default": true, "description": "Leave out releases the user heard or owns."],
                "refresh": ["type": "boolean", "default": false, "description": "Reload from Bandcamp instead of using the cached list."],
                "limit": Self.integer(default: 20, maximum: Self.maxDiggingResults),
            ])
        case .foryouList:
            Self.schema([
                "refresh": ["type": "boolean", "default": false, "description": "Load fresh picks instead of the cached ones."],
                "limit": Self.integer(default: 20, maximum: Self.maxDiggingResults),
            ])
        case .dataChores:
            Self.schema([
                "chore": Self.enumeration(DiggerChore.allCases.map(\.rawValue), default: nil, "What to do."),
                "scope": Self.enumeration(DiggerChoreScope.allCases.map(\.rawValue), default: "memory", "Which list."),
                "goal": Self.string("For rank: what to rank for, such as a peak-time warehouse set."),
                "query": Self.string("For memory: only finds that match these words."),
                "engine": Self.enumeration(DiggerChoreEngine.allCases.map(\.rawValue), default: "auto", "auto uses Ollama when it is running."),
                "limit": Self.integer(default: 30, maximum: Self.maxDiggingResults),
            ], required: ["chore"])
        default:
            Self.schema([:])
        }
    }

    private var sceneParameters: DiggerJSON {
        switch self {
        case .versionCheck:
            Self.schema([
                "artist": Self.string("Artist name. Defaults to the current track's artist."),
                "title": Self.string("Track title with its version, such as Heike (Nelson Machado Mix). Defaults to the current track."),
                "format": Self.enumeration(DiggerVersionFormat.allCases.map(\.rawValue), default: "all", "Only releases in this format."),
                "limit": Self.integer(default: 10, maximum: DiggerVersionQuery.maxCandidates),
            ])
        case .sceneSearch:
            Self.schema([
                "query": Self.boundedString("An artist, label, venue or promoter name.", maximum: DiggerSceneSubject.maxName),
                "limit": Self.integer(default: 10, maximum: Self.maxResults),
            ], required: ["query"])
        case .sceneArtist:
            Self.schema([
                "name": Self.boundedString("Artist name, as a tool returned it.", maximum: DiggerSceneSubject.maxName),
                "bandcamp_url": Self.url("The artist's Bandcamp URL, if a tool returned one."),
                "discogs_id": ["type": "integer", "minimum": 1, "description": "Discogs artist id from scene_search."],
                "ra_slug": Self.string("Resident Advisor slug from scene_search."),
                "mbid": Self.string("MusicBrainz id from scene_search."),
                "limit": Self.integer(default: 10, maximum: Self.maxResults),
            ], required: ["name"])
        case .sceneLabel:
            Self.schema([
                "name": Self.boundedString("Label name, as a tool returned it.", maximum: DiggerSceneSubject.maxName),
                "bandcamp_url": Self.url("The label's Bandcamp URL, if a tool returned one."),
                "discogs_id": ["type": "integer", "minimum": 1, "description": "Discogs label id from scene_search."],
                "limit": Self.integer(default: 10, maximum: Self.maxResults),
            ], required: ["name"])
        case .sceneNextNights:
            Self.schema([
                "refresh": ["type": "boolean", "default": false, "description": "Reload the sources instead of using the cached plan."],
                "limit": Self.integer(default: 20, maximum: Self.maxDiggingResults),
            ])
        default:
            Self.schema([:])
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
            "writes": .string(self.writeScope.rawValue),
            "confirmation": .bool(self.requiresConfirmation),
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

    private static func boundedString(_ description: String, maximum: Int) -> DiggerJSON {
        ["type": "string", "minLength": 1, "maxLength": .number(Double(maximum)), "description": .string(description)]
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

public enum DiggerWriteScope: String, Codable, CaseIterable, Sendable {
    case none
    case local
    case account
}
