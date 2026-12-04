import Foundation

extension KasetctlArguments {
    private static let valueFlags: [String: Set<String>] = [
        "search": ["--kind", "--limit"],
        "artist": ["--limit"],
        "discover": ["--tag", "--format", "--slice", "--limit"],
        "vinyl": ["--artist", "--title"],
        "where-to-buy": ["--artist", "--title"],
        "music-search": ["--limit"],
        "play": ["--track"],
        "music-play": ["--start"],
        "memory": ["--status", "--use", "--crate", "--limit"],
        "memory-save": ["--find", "--url", "--video-id", "--artist", "--title", "--version", "--reason", "--source"],
        "crate-suggest": ["--new", "--reason", "--source"],
        "influence": ["--section", "--limit"],
        "foryou": ["--limit"],
        "chores": ["--scope", "--goal", "--query", "--engine", "--limit"],
        "versions": ["--artist", "--title", "--format", "--limit"],
        "scene-search": ["--limit"],
        "scene-artist": ["--bandcamp-url", "--discogs-id", "--ra-slug", "--mbid", "--limit"],
        "scene-label": ["--bandcamp-url", "--discogs-id", "--limit"],
        "nights": ["--limit"],
    ]

    private static let booleanFlags: [String: Set<String>] = [
        "queue": ["--next"],
        "memory-save": ["--now-playing"],
        "influence": ["--heard", "--refresh"],
        "foryou": ["--refresh"],
        "nights": ["--refresh"],
    ]

    private static let integerFlags: Set<String> = ["--limit", "--track", "--start", "--discogs-id"]

    private static let flagKeys: [String: String] = [
        "--start": "startingAt",
        "--crate": "crate_id",
        "--find": "find_id",
        "--video-id": "video_id",
        "--new": "new_crate_name",
        "--bandcamp-url": "bandcamp_url",
        "--discogs-id": "discogs_id",
        "--ra-slug": "ra_slug",
    ]

    private static let plainVerbs: [String: DiggerTool] = [
        "now-playing": .nowPlaying,
        "page": .currentPage,
        "discover": .bandcampDiscover,
        "vinyl": .findVinyl,
        "where-to-buy": .openWhereToBuy,
        "like": .likeCurrent,
        "foryou": .foryouList,
        "versions": .versionCheck,
        "nights": .sceneNextNights,
    ]

    private static let urlVerbs: [String: DiggerTool] = [
        "release": .bandcampRelease,
        "artist": .bandcampArtist,
        "play": .playBandcamp,
        "open": .openBandcamp,
        "wishlist-add": .bandcampWishlistAdd,
        "follow": .bandcampFollow,
    ]

    private static let queryVerbs: [String: DiggerTool] = [
        "search": .bandcampSearch,
        "music-search": .musicSearch,
        "scene-search": .sceneSearch,
    ]

    private static let videoVerbs: [String: DiggerTool] = [
        "music-play": .playMusic,
        "queue": .queueMusic,
    ]

    private static let playbackVerbs: [String: String] = [
        "pause": "pause",
        "resume": "play",
        "toggle": "toggle",
        "next": "next",
        "previous": "previous",
    ]

    private struct ParsedArguments {
        var verb: String?
        var positionals: [String] = []
        var flags: [String: String] = [:]
        var switches: Set<String> = []
        var bundleID: String?
        var pid: Int32?
        var timeout: TimeInterval?
        var wantsHelp = false
    }

    public static func parse(_ argv: [String]) throws(KasetctlUsageError) -> KasetctlInvocation {
        let parsed = try Self.tokenize(argv)
        guard !parsed.wantsHelp, let verb = parsed.verb else { return KasetctlInvocation(mode: .help) }
        var invocation = try Self.invocation(verb: verb, parsed: parsed)
        invocation.bundleID = parsed.bundleID
        invocation.pid = parsed.pid
        if let timeout = parsed.timeout {
            invocation.timeout = timeout
        } else if let tool = invocation.tool {
            invocation.timeout = tool.defaultTimeout
        }
        return invocation
    }

    private static func tokenize(_ argv: [String]) throws(KasetctlUsageError) -> ParsedArguments {
        var parsed = ParsedArguments()
        var tokens = argv[...]
        while let token = tokens.popFirst() {
            if token == "--help" || token == "-h" {
                parsed.wantsHelp = true
                return parsed
            }
            guard token.hasPrefix("--"), token.count > 2 else {
                if parsed.verb == nil {
                    parsed.verb = token
                } else {
                    parsed.positionals.append(token)
                }
                continue
            }
            var name = token
            var inlineValue: String?
            if let equals = token.firstIndex(of: "=") {
                name = String(token[..<equals])
                inlineValue = String(token[token.index(after: equals)...])
            }
            try Self.applyOption(name, inline: inlineValue, tokens: &tokens, to: &parsed)
        }
        return parsed
    }

    private static func applyOption(
        _ name: String,
        inline: String?,
        tokens: inout ArraySlice<String>,
        to parsed: inout ParsedArguments
    ) throws(KasetctlUsageError) {
        switch name {
        case "--bundle-id":
            parsed.bundleID = try self.value(for: name, inline: inline, from: &tokens)
        case "--pid":
            let raw = try Self.value(for: name, inline: inline, from: &tokens)
            guard let pid = Int32(raw), pid > 0 else { throw KasetctlUsageError("--pid needs a process id.") }
            parsed.pid = pid
        case "--timeout":
            let raw = try Self.value(for: name, inline: inline, from: &tokens)
            guard let seconds = TimeInterval(raw), seconds > 0, seconds <= 3600 else {
                throw KasetctlUsageError("--timeout needs a number of seconds.")
            }
            parsed.timeout = seconds
        default:
            let verb = parsed.verb ?? ""
            if Self.booleanFlags[verb]?.contains(name) == true, inline == nil {
                parsed.switches.insert(name)
            } else if Self.valueFlags[verb]?.contains(name) == true {
                parsed.flags[name] = try Self.value(for: name, inline: inline, from: &tokens)
            } else {
                throw KasetctlUsageError("Unknown option \(name)\(verb.isEmpty ? "" : " for \(verb)").")
            }
        }
    }

    private static func value(
        for name: String,
        inline: String?,
        from tokens: inout ArraySlice<String>
    ) throws(KasetctlUsageError) -> String {
        if let inline {
            guard !inline.isEmpty else { throw KasetctlUsageError("\(name) needs a value.") }
            return inline
        }
        guard let next = tokens.popFirst(), !next.hasPrefix("--") else {
            throw KasetctlUsageError("\(name) needs a value.")
        }
        return next
    }

    private static func flagArguments(_ flags: [String: String]) throws(KasetctlUsageError) -> [String: DiggerJSON] {
        var arguments: [String: DiggerJSON] = [:]
        for (flag, value) in flags {
            let key = Self.flagKeys[flag] ?? String(flag.dropFirst(2))
            if Self.integerFlags.contains(flag) {
                guard let number = Int(value) else { throw KasetctlUsageError("\(flag) needs a whole number.") }
                arguments[key] = .number(Double(number))
            } else {
                arguments[key] = .string(value)
            }
        }
        return arguments
    }

    private static func invocation(verb: String, parsed: ParsedArguments) throws(KasetctlUsageError) -> KasetctlInvocation {
        var arguments = try Self.flagArguments(parsed.flags)
        let positionals = parsed.positionals
        if let tool = Self.plainVerbs[verb] {
            guard positionals.isEmpty else { throw KasetctlUsageError("Too many arguments for \(verb).") }
            if parsed.switches.contains("--refresh") {
                arguments["refresh"] = .bool(true)
            }
            return KasetctlInvocation(mode: .call, tool: tool, arguments: .object(arguments))
        }
        if let invocation = try Self.diggingInvocation(verb: verb, parsed: parsed, arguments: arguments) {
            return invocation
        }
        if let tool = Self.urlVerbs[verb] {
            guard positionals.count == 1 else { throw KasetctlUsageError("\(verb) needs exactly one URL.") }
            arguments["url"] = .string(positionals[0])
            return KasetctlInvocation(mode: .call, tool: tool, arguments: .object(arguments))
        }
        if let tool = Self.queryVerbs[verb] {
            let query = positionals.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { throw KasetctlUsageError("\(verb) needs a query.") }
            arguments["query"] = .string(query)
            return KasetctlInvocation(mode: .call, tool: tool, arguments: .object(arguments))
        }
        if let tool = Self.videoVerbs[verb] {
            guard !positionals.isEmpty else { throw KasetctlUsageError("\(verb) needs at least one videoId.") }
            arguments["videoIds"] = .array(positionals.map(DiggerJSON.string))
            if tool == .queueMusic {
                arguments["next"] = .bool(parsed.switches.contains("--next"))
            }
            return KasetctlInvocation(mode: .call, tool: tool, arguments: .object(arguments))
        }
        if let action = Self.playbackVerbs[verb] {
            guard positionals.isEmpty else { throw KasetctlUsageError("Too many arguments for \(verb).") }
            return KasetctlInvocation(mode: .call, tool: .playback, arguments: ["action": .string(action)])
        }
        return try Self.otherInvocation(verb: verb, positionals: positionals)
    }

    private static func otherInvocation(verb: String, positionals: [String]) throws(KasetctlUsageError) -> KasetctlInvocation {
        switch verb {
        case "help":
            return KasetctlInvocation(mode: .help)
        case "tools", "status", "mcp":
            guard positionals.isEmpty else { throw KasetctlUsageError("\(verb) takes no arguments.") }
            let mode: KasetctlInvocation.Mode = switch verb {
            case "tools": .listTools
            case "mcp": .mcp
            default: .status
            }
            return KasetctlInvocation(mode: mode)
        case "similar":
            guard positionals.count <= 1 else { throw KasetctlUsageError("similar takes at most one URL.") }
            let arguments: DiggerJSON = positionals.first.map { ["url": .string($0)] } ?? .object([:])
            return KasetctlInvocation(mode: .call, tool: .bandcampSimilar, arguments: arguments)
        case "call":
            return try self.callInvocation(positionals)
        default:
            throw KasetctlUsageError("Unknown command \(verb). Run kasetctl --help.")
        }
    }

    private static func diggingInvocation(
        verb: String,
        parsed: ParsedArguments,
        arguments: [String: DiggerJSON]
    ) throws(KasetctlUsageError) -> KasetctlInvocation? {
        var arguments = arguments
        let positionals = parsed.positionals
        switch verb {
        case "memory":
            let query = positionals.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !query.isEmpty {
                arguments["query"] = .string(query)
            }
            return KasetctlInvocation(mode: .call, tool: .memorySearch, arguments: .object(arguments))
        case "memory-save":
            guard positionals.isEmpty else { throw KasetctlUsageError("memory-save takes options only. Quote the reason and the source.") }
            if parsed.switches.contains("--now-playing") {
                arguments["from_now_playing"] = .bool(true)
            }
            return KasetctlInvocation(mode: .call, tool: .memorySave, arguments: .object(arguments))
        case "crate-suggest":
            return try Self.crateSuggestInvocation(positionals: positionals, arguments: arguments)
        case "influence":
            guard positionals.isEmpty else { throw KasetctlUsageError("Too many arguments for influence.") }
            if parsed.switches.contains("--heard") {
                arguments["unheard_only"] = .bool(false)
            }
            if parsed.switches.contains("--refresh") {
                arguments["refresh"] = .bool(true)
            }
            return KasetctlInvocation(mode: .call, tool: .influenceList, arguments: .object(arguments))
        case "scene-artist", "scene-label":
            return try Self.sceneInvocation(verb: verb, positionals: positionals, arguments: arguments)
        case "chores":
            guard positionals.count == 1 else { throw KasetctlUsageError("chores needs one chore: rank, dedup, tags or summary.") }
            arguments["chore"] = .string(positionals[0])
            return KasetctlInvocation(mode: .call, tool: .dataChores, arguments: .object(arguments))
        default:
            return nil
        }
    }

    private static func crateSuggestInvocation(
        positionals: [String],
        arguments: [String: DiggerJSON]
    ) throws(KasetctlUsageError) -> KasetctlInvocation {
        var arguments = arguments
        var ids = positionals
        if arguments["new_crate_name"] == nil {
            guard !ids.isEmpty else { throw KasetctlUsageError("crate-suggest needs a crate id or --new NAME.") }
            arguments["crate_id"] = .string(ids.removeFirst())
        }
        guard !ids.isEmpty else { throw KasetctlUsageError("crate-suggest needs at least one find id.") }
        arguments["find_ids"] = .array(ids.map(DiggerJSON.string))
        return KasetctlInvocation(mode: .call, tool: .crateSuggest, arguments: .object(arguments))
    }

    private static func sceneInvocation(
        verb: String,
        positionals: [String],
        arguments: [String: DiggerJSON]
    ) throws(KasetctlUsageError) -> KasetctlInvocation {
        var arguments = arguments
        let name = positionals.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw KasetctlUsageError("\(verb) needs a name.") }
        arguments["name"] = .string(name)
        return KasetctlInvocation(mode: .call, tool: verb == "scene-artist" ? .sceneArtist : .sceneLabel, arguments: .object(arguments))
    }

    private static func callInvocation(_ positionals: [String]) throws(KasetctlUsageError) -> KasetctlInvocation {
        guard let name = positionals.first, positionals.count <= 2 else {
            throw KasetctlUsageError("call needs a tool name and optional JSON arguments.")
        }
        guard let tool = DiggerTool(rawValue: name) else {
            throw KasetctlUsageError("Unknown tool \(name). Run kasetctl tools.")
        }
        guard positionals.count == 2 else {
            return KasetctlInvocation(mode: .call, tool: tool, arguments: .object([:]))
        }
        guard let parsed = try? DiggerJSON(parsing: positionals[1]), parsed.objectValue != nil else {
            throw KasetctlUsageError("The arguments must be a JSON object, for example '{\"query\":\"dub\"}'.")
        }
        return KasetctlInvocation(mode: .call, tool: tool, arguments: parsed)
    }
}
