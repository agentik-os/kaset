import Foundation
import Observation

struct BandcampDownloadFormat: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let sizeText: String?

    var displayName: String {
        switch self.id {
        case "flac": "FLAC"
        case "wav": "WAV"
        case "aiff-lossless": "AIFF"
        case "alac": "ALAC"
        case "mp3-320": "MP3 320"
        case "mp3-v0": "MP3 V0"
        case "aac-hi": "AAC"
        case "vorbis": "Ogg Vorbis"
        default: self.id.uppercased()
        }
    }

    var isLossless: Bool {
        ["flac", "wav", "aiff-lossless", "alac"].contains(self.id)
    }

    var rank: Int {
        ["flac", "wav", "aiff-lossless", "alac", "mp3-320", "mp3-v0", "aac-hi", "vorbis"].firstIndex(of: self.id) ?? 99
    }
}

enum BandcampDownloadParser {
    static func redownloadURLs(_ json: [String: Any]) -> [String: URL] {
        guard let urls = json["redownload_urls"] as? [String: String] else { return [:] }
        let items = json["items"] as? [[String: Any]] ?? []
        var result: [String: URL] = [:]
        for item in items {
            guard let saleType = item["sale_item_type"] as? String,
                  let saleID = (item["sale_item_id"] as? NSNumber)?.stringValue,
                  let urlString = urls["\(saleType)\(saleID)"],
                  let url = URL(string: urlString),
                  let tralbumID = (item["tralbum_id"] as? NSNumber)?.stringValue
            else { continue }
            let type = item["tralbum_type"] as? String ?? "a"
            result["\(type)\(tralbumID)"] = url
        }
        return result
    }

    static func formats(fromDownloadPageHTML html: String) -> [BandcampDownloadFormat] {
        guard let blob = BandcampParser.jsonAttribute("data-blob", in: html),
              let items = blob["download_items"] as? [[String: Any]],
              let downloads = items.first?["downloads"] as? [String: Any]
        else { return [] }
        return downloads.compactMap { key, value in
            guard let entry = value as? [String: Any],
                  let urlString = entry["url"] as? String,
                  let url = URL(string: urlString)
            else { return nil }
            let size = (entry["size_mb"] as? String) ?? (entry["size_mb"] as? NSNumber).map { "\($0)MB" }
            return BandcampDownloadFormat(id: key, url: url, sizeText: size)
        }
        .sorted { $0.rank < $1.rank }
    }

    static func statusURL(for downloadURL: URL) -> URL? {
        guard var components = URLComponents(url: downloadURL, resolvingAgainstBaseURL: false),
              components.path.contains("/download/")
        else { return nil }
        components.path = components.path.replacingOccurrences(of: "/download/", with: "/statdownload/")
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: ".vrs", value: "1"))
        components.queryItems = items
        return components.url
    }

    static func readyURL(fromStatus data: Data) -> URL? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["result"] as? String) == "ok",
              let urlString = (object["download_url"] as? String) ?? (object["url"] as? String)
        else { return nil }
        return URL(string: urlString.hasPrefix("//") ? "https:" + urlString : urlString)
    }

    static func safeFileName(_ text: String) -> String {
        let cleaned = text.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        return String(cleaned.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
    }
}

@MainActor
@Observable
final class BandcampDownloadService {
    static let shared = BandcampDownloadService()

    enum JobState: Equatable {
        case preparing
        case downloading
        case unpacking
        case done(URL)
        case failed(String)
    }

    private(set) var downloadPages: [String: URL] = [:]
    private(set) var jobs: [String: JobState] = [:]
    private(set) var isLoadingPages = false

    private let logger = DiagnosticsLogger.api

    static var destinationFolder: URL? {
        FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Kaset", isDirectory: true)
            .appendingPathComponent("Bandcamp", isDirectory: true)
    }

    func downloadPage(for tralbumKey: String?) -> URL? {
        tralbumKey.flatMap { self.downloadPages[$0] }
    }

    func loadDownloadPages(fanID: Int64) async {
        guard !self.isLoadingPages else { return }
        self.isLoadingPages = true
        defer { self.isLoadingPages = false }
        var token = "\(Int(Date().timeIntervalSince1970) + 86400)::a::"
        for _ in 0 ..< 20 {
            guard let json = try? await BandcampClient.shared.postJSON(
                "https://bandcamp.com/api/fancollection/1/collection_items",
                body: ["fan_id": fanID, "older_than_token": token, "count": 500]
            ) else { break }
            self.downloadPages.merge(BandcampDownloadParser.redownloadURLs(json)) { $1 }
            guard (json["more_available"] as? Bool) == true, let next = json["last_token"] as? String else { break }
            token = next
        }
    }

    func formats(for pageURL: URL) async throws -> [BandcampDownloadFormat] {
        let html = try await BandcampClient.shared.getHTML(pageURL)
        return BandcampDownloadParser.formats(fromDownloadPageHTML: html)
    }

    func start(_ format: BandcampDownloadFormat, key: String, artist: String, title: String) async {
        self.jobs[key] = .preparing
        do {
            let fileURL = try await self.resolve(format.url)
            self.jobs[key] = .downloading
            let (temporary, response) = try await BandcampClient.shared.downloadFile(fileURL)
            guard let folder = Self.destinationFolder else { throw CocoaError(.fileNoSuchFile) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let baseName = BandcampDownloadParser.safeFileName("\(artist) - \(title) [\(format.displayName)]")
            let suggested = response.suggestedFilename ?? ""
            let fileExtension = (suggested as NSString).pathExtension.isEmpty ? "zip" : (suggested as NSString).pathExtension
            let destination = folder.appendingPathComponent(baseName).appendingPathExtension(fileExtension)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            if fileExtension.lowercased() == "zip" {
                self.jobs[key] = .unpacking
                let unpacked = folder.appendingPathComponent(baseName, isDirectory: true)
                if await Self.unzip(destination, to: unpacked) {
                    try? FileManager.default.removeItem(at: destination)
                    self.jobs[key] = .done(unpacked)
                    return
                }
            }
            self.jobs[key] = .done(destination)
        } catch {
            self.logger.error("Bandcamp download failed")
            self.jobs[key] = .failed(error.localizedDescription)
        }
    }

    private func resolve(_ downloadURL: URL) async throws -> URL {
        guard let statusURL = BandcampDownloadParser.statusURL(for: downloadURL) else { return downloadURL }
        for _ in 0 ..< 30 {
            if let data = try? await BandcampClient.shared.getData(statusURL),
               let ready = BandcampDownloadParser.readyURL(fromStatus: data)
            {
                return ready
            }
            try await Task.sleep(for: .seconds(2))
        }
        return downloadURL
    }

    private static func unzip(_ archive: URL, to folder: URL) async -> Bool {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", archive.path, folder.path]
            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus == 0
            } catch {
                return false
            }
        }.value
    }
}
