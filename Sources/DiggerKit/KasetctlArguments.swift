import Foundation

public struct KasetctlInvocation: Hashable, Sendable {
    public enum Mode: Hashable, Sendable {
        case call
        case listTools
        case status
        case help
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
    ]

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
      wishlist-add <url>                      Ask to add a release to the Bandcamp wishlist (Kaset asks the user first)

    Options:
      --bundle-id ID    Target a Kaset bundle (default: KASET_BUNDLE_ID, then the running Kaset)
      --pid N           Target a Kaset process
      --timeout S       Seconds to wait for Kaset (default 60; 120 for vinyl and similar; 300 for wishlist-add)
    """
}
