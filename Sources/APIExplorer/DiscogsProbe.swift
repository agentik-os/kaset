import Foundation

private let discogsReadOnlyPrefixes = ["/database/search", "/releases/", "/masters/", "/oauth/identity"]

func discogsTokenFileURL() -> URL {
    if let override = ProcessInfo.processInfo.environment["KASET_DISCOGS_TOKEN_FILE"], !override.isEmpty {
        return URL(fileURLWithPath: NSString(string: override).expandingTildeInPath)
    }
    return FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Containers/com.sertacozercan.Kaset.debug/Data/Library/Application Support/Kaset/discogs-token.dat")
}

func discogsProbe(path: String, arguments: [String], outputFile: String?) async -> Bool {
    guard discogsReadOnlyPrefixes.contains(where: { path.hasPrefix($0) }) else {
        print("❌ discogs-get only allows read-only catalogue paths: \(discogsReadOnlyPrefixes.joined(separator: ", "))")
        return false
    }
    guard let tokenData = try? Data(contentsOf: discogsTokenFileURL()) else {
        print("❌ No Discogs token file. Save a token in a debug build, or set KASET_DISCOGS_TOKEN_FILE.")
        return false
    }
    let token = String(decoding: tokenData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !token.isEmpty, var components = URLComponents(string: "https://api.discogs.com" + path) else {
        print("❌ Invalid Discogs path or empty token")
        return false
    }
    let items = arguments.compactMap { argument -> URLQueryItem? in
        let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        return URLQueryItem(name: parts[0], value: parts[1])
    }
    if !items.isEmpty {
        components.queryItems = items
    }
    guard let url = components.url else { return false }
    var request = URLRequest(url: url, timeoutInterval: 20)
    request.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
    request.setValue("Kaset/1.0 +https://github.com/agentik-os/kaset", forHTTPHeaderField: "User-Agent")
    request.setValue("application/vnd.discogs.v2.discogs+json", forHTTPHeaderField: "Accept")
    do {
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        let remaining = http?.value(forHTTPHeaderField: "X-Discogs-Ratelimit-Remaining") ?? "?"
        print("GET \(path) → HTTP \(status), rate limit remaining \(remaining), \(data.count) bytes")
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            print("Top-level keys: \(object.keys.sorted().joined(separator: ", "))")
        }
        if let outputFile {
            try writePrivateOutput(data, to: outputFile)
            print("💾 Saved response to: \(outputFile)")
        }
        return (200 ..< 300).contains(status)
    } catch {
        print("❌ Discogs request failed: \(error.localizedDescription)")
        return false
    }
}
