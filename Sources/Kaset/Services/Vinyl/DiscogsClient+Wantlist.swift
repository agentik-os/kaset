import CryptoKit
import Foundation
import Synchronization

enum DiscogsIdentityCache {
    static let usernames = Mutex<[String: String]>([:])

    static func key(for token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension DiscogsClient {
    func identity(token: String?) async throws -> String {
        let token = try Self.requireToken(token)
        let key = DiscogsIdentityCache.key(for: token)
        if let cached = DiscogsIdentityCache.usernames.withLock({ $0[key] }) {
            return cached
        }
        guard let username = try await self.verify(token: token), !username.isEmpty else {
            throw DiscogsError.invalidToken
        }
        DiscogsIdentityCache.usernames.withLock { $0[key] = username }
        return username
    }

    func isInWantlist(releaseID: Int, token: String?) async throws -> Bool {
        let token = try Self.requireToken(token)
        let path = try await self.wantPath(releaseID: releaseID, token: token)
        do {
            _ = try await self.get(path, token: token)
            return true
        } catch DiscogsError.http(404) {
            return false
        }
    }

    func addToWantlist(releaseID: Int, token: String?) async throws {
        let token = try Self.requireToken(token)
        let path = try await self.wantPath(releaseID: releaseID, token: token)
        _ = try await self.send(method: "PUT", path: path, token: token)
    }

    func removeFromWantlist(releaseID: Int, token: String?) async throws {
        let token = try Self.requireToken(token)
        let path = try await self.wantPath(releaseID: releaseID, token: token)
        do {
            _ = try await self.send(method: "DELETE", path: path, token: token)
        } catch DiscogsError.http(404) {
            return
        }
    }

    private func wantPath(releaseID: Int, token: String) async throws -> String {
        let username = try await self.identity(token: token)
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        let encoded = username.addingPercentEncoding(withAllowedCharacters: allowed) ?? username
        return "/users/\(encoded)/wants/\(releaseID)"
    }
}
