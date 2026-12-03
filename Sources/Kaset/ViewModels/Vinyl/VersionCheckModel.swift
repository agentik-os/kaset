import Foundation
import Observation

struct VersionCheckSession: Identifiable {
    let id = UUID()
    let model: VersionCheckModel
}

@MainActor
@Observable
final class VersionCheckPresenter {
    static let shared = VersionCheckPresenter()

    var session: VersionCheckSession?

    func present(_ request: VersionCheckRequest) {
        self.session = VersionCheckSession(model: VersionCheckModel(request: request))
    }

    func present(_ model: VersionCheckModel) {
        self.session = VersionCheckSession(model: model)
    }
}

@MainActor
@Observable
final class VersionCheckModel {
    static let releaseBudget = 12
    static let concurrentReleases = 3
    static let mastersExpanded = 2

    let request: VersionCheckRequest
    var artist: String
    var title: String
    var formatFilter: VersionFormatFilter {
        didSet { self.refreshAmbiguity() }
    }

    var showOtherVersions = false
    var sortOrder: VersionSortOrder = .year
    var selectedReleaseID: Int?
    var compareIDs: Set<Int> = []

    private(set) var groups: [VersionCandidateGroup] = []
    private(set) var ambiguity = PressingAmbiguity.empty
    private(set) var isLoading = false
    private(set) var hasSearched = false
    private(set) var needsToken = false
    private(set) var errorMessage: String?
    private(set) var rateLimitedRemaining = 0
    private(set) var pinMissingOnDiscogs = false
    private(set) var searchedVersion: TrackVersion

    @ObservationIgnored private let client: DiscogsClient
    @ObservationIgnored private let tokenProvider: @MainActor () -> String?
    @ObservationIgnored private let cache: DiscogsReleaseCache?
    @ObservationIgnored let store: DiggingMemoryStore
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var creditHitIDs: Set<Int> = []
    @ObservationIgnored private var capturedFindID: UUID?

    init(
        request: VersionCheckRequest,
        client: DiscogsClient = .shared,
        tokenProvider: @escaping @MainActor () -> String? = { DiscogsTokenStore.shared.token },
        cache: DiscogsReleaseCache? = .shared,
        store: DiggingMemoryStore = .shared
    ) {
        self.request = request
        self.artist = request.artist
        self.title = request.rawTitle
        self.formatFilter = request.formatFilter
        self.client = client
        self.tokenProvider = tokenProvider
        self.cache = cache
        self.store = store
        self.searchedVersion = request.version
        self.selectedReleaseID = request.pinnedCandidateID
        if self.selectedReleaseID == nil {
            self.selectedReleaseID = self.pinnedRelease?.releaseID
        }
    }

    var version: TrackVersion {
        TrackVersionParser.parse(self.title)
    }

    var duration: TimeInterval? {
        self.request.duration
    }

    var find: DigFind? {
        guard let id = self.findID else { return nil }
        return self.store.find(id: id)
    }

    var findID: UUID? {
        if let id = self.request.findID {
            return id
        }
        if let id = self.capturedFindID, self.store.find(id: id) != nil {
            return id
        }
        return self.store.find(matching: self.request.candidate ?? self.fallbackCandidate)?.id
    }

    var pinnedRelease: DigPinnedRelease? {
        self.find?.pinnedRelease
    }

    var allMatches: [VersionMatch] {
        self.groups.flatMap(\.matches)
    }

    var checkedMatches: [VersionMatch] {
        self.allMatches.filter { $0.release != nil }
    }

    var uncheckedCount: Int {
        self.allMatches.count(where: { $0.verdict == .unchecked })
    }

    var relevantUncheckedCount: Int {
        self.allMatches.count { match in
            guard match.verdict == .unchecked else { return false }
            return match.stub.map(self.formatFilter.accepts) ?? true
        }
    }

    var carryingMatches: [VersionMatch] {
        self.checkedMatches.filter { match in
            guard let release = match.release else { return false }
            return match.verdict.carriesVersion && self.formatFilter.accepts(release)
        }
    }

    var selectedMatch: VersionMatch? {
        guard let id = self.selectedReleaseID else { return nil }
        return self.allMatches.first { $0.id == id && $0.release != nil }
    }

    var autoChoice: VersionMatch? {
        guard case .single = self.ambiguity.kind, let id = self.ambiguity.candidateIDs.first,
              let match = self.allMatches.first(where: { $0.id == id }), match.verdict == .exact
        else { return nil }
        return match
    }

    var autoWantChoice: VersionMatch? {
        guard let match = self.autoChoice, let release = match.release,
              self.relevantUncheckedCount == 0, self.rateLimitedRemaining == 0, self.errorMessage == nil,
              self.formatFilter != .all || release.isPhysical
        else { return nil }
        return match
    }

    var hasNothingFound: Bool {
        self.hasSearched && self.groups.isEmpty && self.rateLimitedRemaining == 0 && self.errorMessage == nil
    }

    var headline: String {
        let count = self.carryingMatches.count
        let name = self.searchedVersion.displayTitle
        if count == 0 {
            return self.hasSearched && self.rateLimitedRemaining == 0 ? String(localized: "No record found with \(name)") : name
        }
        return count == 1 ? String(localized: "\(name) is on 1 record") : String(localized: "\(name) is on \(count) records")
    }

    func visibleMatches(in group: VersionCandidateGroup) -> [VersionMatch] {
        let filtered = group.matches.filter { match in
            if let release = match.release {
                guard self.formatFilter.accepts(release) else { return false }
            } else if let stub = match.stub, !self.formatFilter.accepts(stub) {
                return false
            }
            if self.showOtherVersions {
                return true
            }
            switch match.verdict {
            case .exact, .likely, .unchecked: return true
            case .otherVersion, .notOnRelease: return match.id == self.selectedReleaseID
            }
        }
        return filtered.sorted(by: self.sortComparator)
    }

    func hiddenOtherVersions(in group: VersionCandidateGroup) -> [String: Int] {
        guard !self.showOtherVersions else { return [:] }
        var names: [String: Int] = [:]
        for match in group.matches where match.id != self.selectedReleaseID {
            if case let .otherVersion(name) = match.verdict {
                names[name, default: 0] += 1
            }
        }
        return names
    }

    func search() async {
        guard let token = self.tokenProvider(), !token.isEmpty else {
            self.needsToken = true
            self.hasSearched = true
            return
        }
        self.needsToken = false
        self.runID += 1
        let runID = self.runID
        self.isLoading = true
        self.errorMessage = nil
        self.rateLimitedRemaining = 0
        self.groups = []
        self.ambiguity = .empty
        self.creditHitIDs = []
        let version = self.version
        self.searchedVersion = version
        defer {
            if runID == self.runID {
                self.isLoading = false
                self.hasSearched = true
            }
        }

        do {
            let hits = try await self.searchHits(version: version, token: token)
            guard runID == self.runID else { return }
            self.groups = self.groupHits(hits)
            let format = self.formatFilter.discogsName
            for masterID in Self.topMasters(hits) {
                async let master = try? self.client.master(id: masterID, token: token, cache: self.cache)
                async let versions = self.client.masterVersions(id: masterID, token: token, format: format, perPage: 100)
                let page = try await versions
                let loadedMaster = await master
                guard runID == self.runID else { return }
                if let index = self.groups.firstIndex(where: { $0.masterID == masterID }) {
                    self.groups[index].master = loadedMaster
                    self.mergeVersions(page, format: format, into: index)
                }
            }
            var order = self.fetchOrder(hits: hits)
            if let pinned = self.request.pinnedCandidateID ?? self.pinnedRelease?.releaseID {
                order.removeAll { $0 == pinned }
                order.insert(pinned, at: 0)
            }
            await self.fetch(Array(order.prefix(Self.releaseBudget)), token: token, runID: runID)
            await self.refreshPinIfNeeded(token: token, runID: runID)
        } catch DiscogsError.rateLimited {
            guard runID == self.runID else { return }
            self.rateLimitedRemaining = max(self.uncheckedCount, 1)
            self.refreshAmbiguity()
        } catch {
            guard runID == self.runID else { return }
            self.errorMessage = error.localizedDescription
        }
    }

    func retry() async {
        if self.uncheckedCount > 0 {
            await self.checkMore()
        } else {
            await self.search()
        }
    }

    func reloadVersionsForFormat() async {
        guard let token = self.tokenProvider(), !token.isEmpty else { return }
        let format = self.formatFilter.discogsName
        let stale = self.groups.compactMap { group -> Int? in
            guard let masterID = group.masterID, group.totalVersions != nil, let fetched = group.versionsFormat, fetched != format else { return nil }
            return masterID
        }
        guard !stale.isEmpty else { return }
        let runID = self.runID
        for masterID in stale {
            do {
                let page = try await self.client.masterVersions(id: masterID, token: token, format: format, perPage: 100)
                guard runID == self.runID else { return }
                if let index = self.groups.firstIndex(where: { $0.masterID == masterID }) {
                    self.mergeVersions(page, format: format, into: index)
                }
            } catch DiscogsError.rateLimited {
                guard runID == self.runID else { return }
                self.rateLimitedRemaining = max(self.uncheckedCount, 1)
                break
            } catch {
                DiagnosticsLogger.api.error("Discogs versions \(masterID) failed: \(error.localizedDescription)")
                break
            }
        }
        guard runID == self.runID, format == self.formatFilter.discogsName else { return }
        self.refreshAmbiguity()
    }

    func checkMore(_ count: Int = VersionCheckModel.releaseBudget) async {
        guard let token = self.tokenProvider(), !token.isEmpty else {
            self.needsToken = true
            return
        }
        let ids = self.allMatches.filter { $0.verdict == .unchecked }.map(\.id)
        guard !ids.isEmpty else { return }
        self.isLoading = true
        self.rateLimitedRemaining = 0
        let runID = self.runID
        await self.fetch(Array(ids.prefix(count)), token: token, runID: runID)
        if runID == self.runID {
            self.isLoading = false
        }
    }

    func check(_ releaseID: Int) async {
        guard let token = self.tokenProvider(), !token.isEmpty else { return }
        await self.fetch([releaseID], token: token, runID: self.runID)
    }

    @discardableResult
    func pin(_ match: VersionMatch, at date: Date = .now) -> UUID? {
        guard let release = match.release, let findID = self.ensureFind(at: date) else { return nil }
        let confidence: DigPinConfidence = switch match.verdict {
        case .exact: .exact
        case .likely: .likely
        default: .chosenByUser
        }
        let pin = DigPinnedRelease(
            release: release,
            track: match.track,
            versionDisplay: self.searchedVersion.displayVersion,
            confidence: confidence,
            alternatives: self.ambiguity.candidateIDs,
            at: date
        )
        self.store.update(findID, at: date) { $0.pin(pin) }
        return findID
    }

    func removePin() {
        guard let findID = self.findID else { return }
        self.store.update(findID) { $0.unpin() }
    }

    func pinnedRelease(for match: VersionMatch, at date: Date = .now) -> DigPinnedRelease? {
        guard let release = match.release else { return nil }
        let confidence: DigPinConfidence = match.verdict == .exact ? .exact : (match.verdict == .likely ? .likely : .chosenByUser)
        return DigPinnedRelease(
            release: release,
            track: match.track,
            versionDisplay: self.searchedVersion.displayVersion,
            confidence: confidence,
            alternatives: self.ambiguity.candidateIDs,
            at: date
        )
    }

    func ensureFind(at date: Date = .now) -> UUID? {
        if let id = self.findID, self.store.find(id: id) != nil {
            return id
        }
        let candidate = self.request.candidate ?? self.fallbackCandidate
        let id = self.store.capture(candidate, via: self.request.captureVia, at: date)?.findID
        self.capturedFindID = id
        return id
    }

    var discogsWebSearchURL: URL? {
        var components = URLComponents(string: "https://www.discogs.com/search/")
        components?.queryItems = [
            URLQueryItem(name: "q", value: [self.artist, self.version.baseTitle].filter { !$0.isEmpty }.joined(separator: " ")),
            URLQueryItem(name: "type", value: "release"),
        ]
        return components?.url
    }

    private var fallbackCandidate: DigCaptureCandidate {
        let split = DigVersionParser.split(self.title)
        let subject = DigSubject(
            kind: .track,
            title: split.title,
            artist: self.artist.isEmpty ? nil : self.artist,
            version: split.version,
            release: self.request.releaseTitle,
            label: self.request.label,
            durationSeconds: self.request.duration
        )
        return DigCaptureCandidate(subject: subject, source: self.request.source.digSource)
    }

    private func mergeVersions(_ page: DiscogsMasterVersionsPage, format: String?, into index: Int) {
        self.groups[index].totalVersions = page.totalItems
        self.groups[index].versionsFormat = format
        let known = Set(self.groups[index].matches.map(\.id))
        self.groups[index].matches += page.versions.filter { !known.contains($0.id) }.map(VersionMatch.unchecked)
    }

    private func searchHits(version: TrackVersion, token: String) async throws -> [DiscogsSearchHit] {
        let artist = self.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = version.baseTitle
        let credit = version.primaryCredit
        async let byArtist = self.client.searchReleases(artist: artist, track: base, credit: nil, query: nil, token: token)
        async let byCredit: [DiscogsSearchHit] = credit == nil
            ? []
            : self.client.searchReleases(artist: nil, track: base, credit: credit, query: nil, token: token)
        let artistHits = try await byArtist
        let creditHits = try await byCredit
        self.creditHitIDs = Set(creditHits.map(\.id))
        var hits = creditHits
        let known = Set(hits.map(\.id))
        hits += artistHits.filter { !known.contains($0.id) }
        if hits.isEmpty {
            hits = try await self.client.searchReleases(
                artist: nil,
                track: nil,
                credit: nil,
                query: [artist, base].filter { !$0.isEmpty }.joined(separator: " "),
                token: token
            )
        }
        return hits
    }

    private func groupHits(_ hits: [DiscogsSearchHit]) -> [VersionCandidateGroup] {
        var order: [Int?] = []
        var buckets: [Int: [DiscogsSearchHit]] = [:]
        for hit in hits {
            let key = hit.masterID ?? 0
            if buckets[key] == nil {
                order.append(hit.masterID)
            }
            buckets[key, default: []].append(hit)
        }
        return order.map { masterID in
            VersionCandidateGroup(masterID: masterID, master: nil, totalVersions: nil, matches: (buckets[masterID ?? 0] ?? []).map { hit in
                VersionMatch.unchecked(DiscogsMasterVersion(
                    id: hit.id,
                    title: hit.title,
                    label: hit.labels.first,
                    catnos: [hit.catno].compactMap(\.self),
                    country: hit.country,
                    released: hit.year,
                    formatText: hit.formats.flatMap { [$0.name] + $0.descriptions }.joined(separator: ", "),
                    majorFormats: hit.formats.map(\.name),
                    thumbURL: hit.thumbURL
                ))
            })
        }
    }

    private static func topMasters(_ hits: [DiscogsSearchHit]) -> [Int] {
        var counts: [Int: Int] = [:]
        var firstSeen: [Int: Int] = [:]
        for (index, hit) in hits.enumerated() {
            guard let master = hit.masterID else { continue }
            counts[master, default: 0] += 1
            firstSeen[master] = firstSeen[master] ?? index
        }
        return counts.keys
            .sorted { lhs, rhs in
                if counts[lhs] != counts[rhs] {
                    return (counts[lhs] ?? 0) > (counts[rhs] ?? 0)
                }
                return (firstSeen[lhs] ?? 0) < (firstSeen[rhs] ?? 0)
            }
            .prefix(Self.mastersExpanded)
            .map(\.self)
    }

    private func fetchOrder(hits: [DiscogsSearchHit]) -> [Int] {
        var order = hits.filter { self.creditHitIDs.contains($0.id) }.map(\.id)
        for hit in hits where !order.contains(hit.id) {
            order.append(hit.id)
        }
        for match in self.allMatches where match.verdict == .unchecked && !order.contains(match.id) {
            if let stub = match.stub, !self.formatFilter.accepts(stub) {
                continue
            }
            order.append(match.id)
        }
        return order
    }

    private func fetch(_ ids: [Int], token: String, runID: Int) async {
        var rateLimited = false
        let client = self.client
        let cache = self.cache
        var start = 0
        while start < ids.count, !rateLimited {
            let batch = Array(ids[start ..< min(start + Self.concurrentReleases, ids.count)])
            start += batch.count
            let results = await withTaskGroup(of: (Int, Result<DiscogsRelease, any Error>).self) { group in
                for id in batch {
                    group.addTask {
                        do {
                            return try await (id, .success(client.release(id: id, token: token, cache: cache)))
                        } catch {
                            return (id, .failure(error))
                        }
                    }
                }
                var collected: [(Int, Result<DiscogsRelease, any Error>)] = []
                for await result in group {
                    collected.append(result)
                }
                return collected
            }
            guard runID == self.runID else { return }
            for (id, result) in results {
                switch result {
                case let .success(release):
                    self.apply(release)
                case let .failure(error):
                    if case DiscogsError.rateLimited = error {
                        rateLimited = true
                    } else if !(error is CancellationError) {
                        DiagnosticsLogger.api.error("Discogs release \(id) failed: \(error.localizedDescription)")
                    }
                }
            }
        }
        guard runID == self.runID else { return }
        if rateLimited {
            self.rateLimitedRemaining = max(self.uncheckedCount, 1)
        }
        self.refreshAmbiguity()
    }

    private func apply(_ release: DiscogsRelease) {
        let match = VersionMatcher.match(
            artist: self.artist,
            version: self.searchedVersion,
            duration: self.request.duration,
            source: self.request.source,
            release: release
        )
        for groupIndex in self.groups.indices {
            if let index = self.groups[groupIndex].matches.firstIndex(where: { $0.id == release.id }) {
                self.groups[groupIndex].matches[index] = match
                return
            }
        }
        if let index = self.groups.firstIndex(where: { $0.masterID == release.masterID }) {
            self.groups[index].matches.append(match)
        } else {
            self.groups.append(VersionCandidateGroup(masterID: release.masterID, master: nil, totalVersions: nil, matches: [match]))
        }
    }

    private func refreshAmbiguity() {
        let matches = self.checkedMatches.filter { match in
            guard let release = match.release else { return false }
            return self.formatFilter.accepts(release)
        }
        self.ambiguity = PressingAmbiguityAnalyzer.analyze(matches, source: self.request.source, uncheckedCount: self.relevantUncheckedCount)
        if self.selectedReleaseID == nil, let auto = self.autoChoice {
            self.selectedReleaseID = auto.id
        }
    }

    private func refreshPinIfNeeded(token: String, runID: Int) async {
        guard let findID = self.findID, let pin = self.store.find(id: findID)?.pinnedRelease, pin.needsRefresh(at: .now) else { return }
        do {
            let release = try await self.client.release(id: pin.releaseID, token: token, cache: self.cache)
            guard runID == self.runID else { return }
            self.store.update(findID) { find in
                guard let current = find.pinnedRelease, current.releaseID == release.id else { return }
                find.pin(current.refreshed(from: release, at: .now))
            }
        } catch DiscogsError.http(404) {
            self.pinMissingOnDiscogs = true
        } catch {
            return
        }
    }

    private func sortComparator(_ lhs: VersionMatch, _ rhs: VersionMatch) -> Bool {
        if lhs.verdict.weight != rhs.verdict.weight {
            return lhs.verdict.weight > rhs.verdict.weight
        }
        switch self.sortOrder {
        case .year:
            return (self.year(of: lhs) ?? "9999") < (self.year(of: rhs) ?? "9999")
        case .country:
            return (lhs.release?.country ?? lhs.stub?.country ?? "") < (rhs.release?.country ?? rhs.stub?.country ?? "")
        case .catalogNumber:
            return (lhs.release?.catalogNumbers.first ?? lhs.stub?.catnos.first ?? "") < (rhs.release?.catalogNumbers.first ?? rhs.stub?.catnos.first ?? "")
        }
    }

    private func year(of match: VersionMatch) -> String? {
        match.release?.yearText ?? match.stub?.released.map { String($0.prefix(4)) }
    }
}
