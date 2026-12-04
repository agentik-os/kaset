import Foundation

public struct KasetctlInvocation: Hashable, Sendable {
    public enum Mode: Hashable, Sendable {
        case call
        case listTools
        case status
        case help
        case mcp
    }

    public var mode: Mode
    public var tool: DiggerTool?
    public var arguments: DiggerJSON
    public var bundleID: String?
    public var pid: Int32?
    public var timeout: TimeInterval

    public init(
        mode: Mode,
        tool: DiggerTool? = nil,
        arguments: DiggerJSON = .object([:]),
        bundleID: String? = nil,
        pid: Int32? = nil,
        timeout: TimeInterval = 60
    ) {
        self.mode = mode
        self.tool = tool
        self.arguments = arguments
        self.bundleID = bundleID
        self.pid = pid
        self.timeout = timeout
    }
}

public struct KasetctlUsageError: Error, Hashable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

public enum KasetctlArguments {
    public static let verbs = [
        "tools", "status", "call", "now-playing", "page",
        "search", "release", "artist", "similar", "discover",
        "vinyl", "music-search",
        "play", "open", "music-play", "queue",
        "pause", "resume", "toggle", "next", "previous",
        "where-to-buy", "wishlist-add",
        "memory", "memory-save", "crate-suggest", "like",
        "influence", "foryou", "chores",
        "versions", "scene-search", "scene-artist", "scene-label", "nights", "follow",
        "mcp",
    ]

    public static let transportVerbs: Set = ["mcp"]

    public static var agentVerbs: [String] {
        self.verbs.filter { !self.transportVerbs.contains($0) }
    }

    public static let usage = """
    Usage: kasetctl <command> [options]

    Commands (each prints one JSON object {ok, tool, result|error}):
      tools                                   List the DIGGER tools and their JSON schemas
      status                                  Whether Kaset is running
      call <tool> ['<json>']                  Call any tool with JSON arguments
      now-playing                             What is playing
      page                                    What Kaset shows
      search <query...> [--kind K] [--limit N]   Search Bandcamp (K: any, album, track, artist, label)
      release <url>                           Bandcamp album or track details
      artist <url> [--limit N]                Bandcamp artist or label and releases
      similar [<url>]                         Recommended releases and similar artists & labels
      discover [--tag T] [--format F] [--slice S] [--limit N]   Bandcamp Discover (F: all, vinyl, cd, cassette; S: top, new)
      vinyl [--artist A] [--title T]          Discogs pressings, shop offers and store links
      music-search <query...> [--limit N]     Search YouTube Music songs
      play <url> [--track N]                  Play a Bandcamp album or track
      open <url>                              Show a Bandcamp page in Kaset
      music-play <videoId...> [--start N]     Play YouTube Music videoIds
      queue <videoId...> [--next]             Queue YouTube Music videoIds
      pause | resume | toggle | next | previous   Control playback
      where-to-buy [--artist A] [--title T]   Open the Where to buy sheet
      wishlist-add <url>                      Add a release to the Bandcamp wishlist (on its own within the daily quota, else Kaset asks)
      follow <url>                            Follow a Bandcamp artist or label (on its own within the daily quota, else Kaset asks)
      memory [<query...>] [--status S] [--use U] [--crate ID] [--limit N]   Search the digging memory (finds and crates)
      memory-save (--now-playing | --url U | --video-id V | --find ID) [--artist A --title T --version X] --reason R --source S
                                              Save a find, or add a DIGGER note to a find
      crate-suggest (<crate-id> | --new NAME) <find-id...> --reason R --source S   Suggest finds for a crate
      like                                    Like what is playing (on its own within the daily quota, else Kaset asks)
      influence [--section all|releases|influences] [--heard] [--refresh] [--limit N]   New releases and influences to follow
      foryou [--refresh] [--limit N]          Bandcamp For you picks with reasons
      chores <rank|dedup|tags|summary> [--scope memory|influence|foryou] [--goal G] [--query Q] [--engine auto|ollama|builtin] [--limit N]
                                              Data chores, on the local Ollama model when it runs
      versions [--artist A] [--title T] [--format all|vinyl|cd|digital] [--limit N]   Which Discogs records carry this exact version
      scene-search <query...> [--limit N]     Search artists, labels, venues and promoters in Scenes
      scene-artist <name...> [--bandcamp-url U] [--discogs-id N] [--ra-slug S] [--mbid M] [--limit N]   An artist's events, scene and similar artists
      scene-label <name...> [--bandcamp-url U] [--discogs-id N] [--limit N]   A label's roster, releases, showcases and similar labels
      nights [--refresh] [--limit N]          Next nights near the user's places where artists they dig play
      mcp                                     Serve the tools over MCP on stdin and stdout

    Options:
      --bundle-id ID    Target a Kaset bundle (default: KASET_BUNDLE_ID, then the running Kaset)
      --pid N           Target a Kaset process
      --timeout S       Seconds to wait for Kaset (default 60; 120 for vinyl, similar, scene-search, scene-artist and scene-label; 180 for influence, foryou, versions and nights; 300 for wishlist-add, follow, like and chores)
    """
}
