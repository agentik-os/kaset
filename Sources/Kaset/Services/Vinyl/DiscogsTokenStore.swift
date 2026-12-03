import Foundation
import Observation

@MainActor
@Observable
final class DiscogsTokenStore {
    static let shared = DiscogsTokenStore()

    private(set) var hasToken = false

    @ObservationIgnored private var cachedToken: String?
    @ObservationIgnored private var didLoad = false
    @ObservationIgnored private let keychain = KeychainCredentialStore()
    private let logger = DiagnosticsLogger.api

    var token: String? {
        self.loadIfNeeded()
        return self.cachedToken
    }

    func save(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            self.remove()
            return
        }
        do {
            try self.write(trimmed)
            self.cachedToken = trimmed
            self.hasToken = true
            self.didLoad = true
        } catch {
            self.logger.error("Discogs token could not be saved")
        }
    }

    func remove() {
        self.erase()
        self.cachedToken = nil
        self.hasToken = false
        self.didLoad = true
    }

    func loadIfNeeded() {
        guard !self.didLoad else { return }
        self.didLoad = true
        self.cachedToken = self.read()
        self.hasToken = self.cachedToken != nil
    }

    #if DEBUG
        private var fileURL: URL? {
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("Kaset", isDirectory: true)
                .appendingPathComponent("discogs-token.dat")
        }

        private func read() -> String? {
            guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
            let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }

        private func write(_ token: String) throws {
            guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(token.utf8).write(to: fileURL, options: [.atomic, .completeFileProtection])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }

        private func erase() {
            guard let fileURL else { return }
            try? FileManager.default.removeItem(at: fileURL)
        }
    #else
        private func read() -> String? {
            self.keychain.getDiscogsToken()
        }

        private func write(_ token: String) throws {
            try self.keychain.saveDiscogsToken(token)
        }

        private func erase() {
            self.keychain.removeDiscogsToken()
        }
    #endif
}
