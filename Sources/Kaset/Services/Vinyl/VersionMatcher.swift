import Foundation

enum VersionMatcher {
    private struct TrackEvidence {
        let track: DiscogsTrack
        let isSameVersion: Bool
        let isExactEvidence: Bool
        let reasons: [VersionMatchReason]
        let otherVersionName: String?

        var rank: Int {
            if self.isSameVersion {
                return self.isExactEvidence ? 2 : 1
            }
            return 0
        }
    }

    static func match(
        artist: String,
        version: TrackVersion,
        duration: TimeInterval?,
        source: VersionCheckSource,
        release: DiscogsRelease
    ) -> VersionMatch {
        let extraReasons = self.extraReasons(for: release)
        let requestBase = TitleNormalizer.normalize(version.baseTitle)
        let candidates = release.tracks.filter { track in
            self.sameBaseTitle(requestBase, TrackVersionParser.parse(track.title).baseTitle)
        }
        guard !candidates.isEmpty else {
            return VersionMatch(id: release.id, release: release, stub: nil, track: nil, verdict: .notOnRelease, reasons: extraReasons, score: 0)
        }
        let remixCredits = candidates.map { track in
            self.remixCredits(for: track, in: release, candidateCount: candidates.count)
        }
        guard self.artistGate(artist, release: release, tracks: candidates, remixCredits: remixCredits.flatMap(\.self)) else {
            return VersionMatch(
                id: release.id,
                release: release,
                stub: nil,
                track: nil,
                verdict: .notOnRelease,
                reasons: [.artistNotCredited] + extraReasons,
                score: 0
            )
        }

        let evidence = zip(candidates, remixCredits).map { track, credits in
            self.evidence(for: track, version: version, remixCredits: credits)
        }
        guard let best = evidence.max(by: { $0.rank < $1.rank }) else {
            return VersionMatch(id: release.id, release: release, stub: nil, track: nil, verdict: .notOnRelease, reasons: extraReasons, score: 0)
        }

        guard best.isSameVersion else {
            var names: [String] = []
            for item in evidence {
                if let name = item.otherVersionName, !names.contains(name) {
                    names.append(name)
                }
            }
            let name = names.first ?? String(localized: "Original")
            return VersionMatch(
                id: release.id,
                release: release,
                stub: nil,
                track: best.track,
                verdict: .otherVersion(name),
                reasons: [.onlyOtherVersions(names)] + extraReasons,
                score: VersionMatchVerdict.otherVersion(name).weight
            )
        }

        var reasons = best.reasons
        var lengthAgrees = false
        var lengthMissing = true
        if let heard = duration, heard > 0 {
            if let discogs = best.track.duration {
                lengthMissing = false
                let delta = heard - discogs
                let tolerance = source.lengthTolerance
                if delta >= -tolerance.shorter, delta <= tolerance.longer {
                    lengthAgrees = true
                    reasons.append(.lengthAgrees(discogs: discogs, heard: heard))
                } else {
                    reasons.append(.lengthDiffers(discogs: discogs, heard: heard))
                }
            } else {
                reasons.append(.noLengthOnDiscogs)
            }
        } else if best.track.duration == nil {
            reasons.append(.noLengthOnDiscogs)
        }

        let isExact = lengthAgrees || (lengthMissing && best.isExactEvidence)
        let verdict: VersionMatchVerdict = isExact ? .exact : .likely
        return VersionMatch(
            id: release.id,
            release: release,
            stub: nil,
            track: best.track,
            verdict: verdict,
            reasons: reasons + extraReasons,
            score: verdict.weight + (lengthAgrees ? 0.1 : 0)
        )
    }

    static func sameBaseTitle(_ normalizedRequest: String, _ trackBase: String) -> Bool {
        let normalizedTrack = TitleNormalizer.normalize(trackBase)
        guard !normalizedRequest.isEmpty, !normalizedTrack.isEmpty else { return false }
        if normalizedRequest == normalizedTrack {
            return true
        }
        return TitleNormalizer.jaccard(
            Set(normalizedRequest.split(separator: " ").map(String.init)),
            Set(normalizedTrack.split(separator: " ").map(String.init))
        ) >= 0.8
    }

    static func artistGate(_ artist: String, release: DiscogsRelease, tracks: [DiscogsTrack], remixCredits: [DiscogsCredit]) -> Bool {
        let request = TitleNormalizer.artist(artist)
        guard !request.isEmpty else { return true }
        let parts = Set(
            artist
                .replacingOccurrences(of: #"(?i)\s+(feat\.?|ft\.?|featuring|x|vs\.?|and|with)\s+"#, with: ",", options: .regularExpression)
                .components(separatedBy: CharacterSet(charactersIn: ",&/"))
                .map(TitleNormalizer.artist)
                .filter { !$0.isEmpty }
        )
        let credited = (release.artists + tracks.flatMap(\.artists) + remixCredits)
            .flatMap { [TitleNormalizer.artist($0.name), TitleNormalizer.artist($0.displayName)] }
            .filter { !$0.isEmpty }
        let paddedRequest = " \(request) "
        return credited.contains { name in
            name == request || parts.contains(name) || (name.count >= 3 && paddedRequest.contains(" \(name) "))
        }
    }

    static func remixCredits(for track: DiscogsTrack, in release: DiscogsRelease, candidateCount: Int) -> [DiscogsCredit] {
        var credits = track.extraArtists.filter(\.isRemix)
        for credit in release.extraArtists where credit.isRemix {
            let tracks = credit.tracks.trimmingCharacters(in: .whitespaces)
            if tracks.isEmpty {
                if candidateCount == 1 {
                    credits.append(credit)
                }
            } else if self.positions(tracks, cover: track.position) {
                credits.append(credit)
            }
        }
        return credits
    }

    static func positions(_ spec: String, cover position: String) -> Bool {
        let target = position.trimmingCharacters(in: .whitespaces).uppercased()
        guard !target.isEmpty else { return false }
        for part in spec.uppercased().components(separatedBy: ",") {
            let item = part.trimmingCharacters(in: .whitespaces)
            if let range = item.range(of: " TO ") {
                let lower = item[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let upper = item[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if self.position(target, isBetween: lower, and: upper) {
                    return true
                }
            } else if item == target || (item.count == 1 && target.hasPrefix(item)) {
                return true
            }
        }
        return false
    }

    private static func position(_ target: String, isBetween lower: String, and upper: String) -> Bool {
        let key: (String) -> (String, Int) = { value in
            let letters = String(value.prefix { $0.isLetter })
            let number = Int(value.drop { $0.isLetter }.prefix { $0.isNumber }) ?? 0
            return (letters, number)
        }
        let (tl, tn) = key(target)
        let (ll, ln) = key(lower)
        let (ul, un) = key(upper)
        let afterLower = tl > ll || (tl == ll && (ln == 0 || tn >= ln))
        let beforeUpper = tl < ul || (tl == ul && (un == 0 || tn <= un))
        return afterLower && beforeUpper
    }

    private static func evidence(for track: DiscogsTrack, version: TrackVersion, remixCredits: [DiscogsCredit]) -> TrackEvidence {
        let parsed = TrackVersionParser.parse(track.title)
        let otherName = parsed.kind.isOriginal ? String(localized: "Original") : parsed.displayVersion
        let titleReason = VersionMatchReason.titleMatches(position: track.position.isEmpty ? "–" : track.position)

        if version.kind.isOriginal {
            if parsed.kind.isOriginal, remixCredits.isEmpty {
                let reason: VersionMatchReason = parsed.descriptors.isEmpty ? .noVersionNameMeansOriginal : titleReason
                return TrackEvidence(track: track, isSameVersion: true, isExactEvidence: true, reasons: [reason], otherVersionName: nil)
            }
            return TrackEvidence(track: track, isSameVersion: false, isExactEvidence: false, reasons: [], otherVersionName: otherName)
        }

        if let credit = version.primaryCredit {
            let creditTokens = TitleNormalizer.tokens(credit)
            let remixTokens = remixCredits.reduce(into: Set<String>()) { tokens, entry in
                tokens.formUnion(TitleNormalizer.tokens(entry.name))
                tokens.formUnion(TitleNormalizer.tokens(entry.displayName))
            }
            if !creditTokens.isEmpty, creditTokens.isSubset(of: remixTokens), let first = remixCredits.first {
                return TrackEvidence(
                    track: track,
                    isSameVersion: true,
                    isExactEvidence: true,
                    reasons: [.remixCreditOnDiscogs(name: first.displayName)],
                    otherVersionName: nil
                )
            }
        }

        let requestDescriptor = TitleNormalizer.normalize(version.descriptorText)
        let trackDescriptor = TitleNormalizer.normalize(parsed.descriptorText)
        if !requestDescriptor.isEmpty, requestDescriptor == trackDescriptor {
            return TrackEvidence(track: track, isSameVersion: true, isExactEvidence: true, reasons: [titleReason], otherVersionName: nil)
        }

        if let credit = version.primaryCredit {
            let creditTokens = TitleNormalizer.tokens(credit)
            let trackTokens = parsed.creditNames.reduce(into: Set<String>()) { $0.formUnion(TitleNormalizer.tokens($1)) }
                .union(TitleNormalizer.tokens(parsed.descriptorText))
            if !creditTokens.isEmpty, creditTokens.isSubset(of: trackTokens), parsed.kind.isCompatible(with: version.kind) {
                return TrackEvidence(track: track, isSameVersion: true, isExactEvidence: true, reasons: [titleReason], otherVersionName: nil)
            }
        }

        if !parsed.descriptors.isEmpty, parsed.kind.isCompatible(with: version.kind) {
            let overlap = TitleNormalizer.jaccard(TitleNormalizer.tokens(version.descriptorText), TitleNormalizer.tokens(parsed.descriptorText))
            if overlap >= 0.5 {
                return TrackEvidence(
                    track: track,
                    isSameVersion: true,
                    isExactEvidence: false,
                    reasons: [.versionNamedDifferently(here: parsed.displayVersion, heard: version.displayVersion)],
                    otherVersionName: nil
                )
            }
        }
        return TrackEvidence(track: track, isSameVersion: false, isExactEvidence: false, reasons: [], otherVersionName: otherName)
    }

    private static func extraReasons(for release: DiscogsRelease) -> [VersionMatchReason] {
        var reasons: [VersionMatchReason] = []
        if release.isRemastered {
            reasons.append(.remastered)
        }
        if release.isUnofficial {
            reasons.append(.unofficial)
        }
        if release.needsVote {
            reasons.append(.needsVote)
        }
        return reasons
    }
}

enum PressingAmbiguityAnalyzer {
    static let maximumCompared = 6

    static func analyze(_ matches: [VersionMatch], source: VersionCheckSource, uncheckedCount: Int = 0) -> PressingAmbiguity {
        let exact = matches.filter { $0.verdict == .exact && $0.release != nil }
        let pool = exact.isEmpty ? matches.filter { $0.verdict == .likely && $0.release != nil } : exact
        let releases = pool.compactMap(\.release)
        var sentences: [String] = []
        let streamNote = source.isStream
            ? String(localized: "The audio you played can't tell pressings apart; it identifies the version only.")
            : nil
        let needsVoteNote = releases.contains(where: \.needsVote)
            ? String(localized: "Some of these entries are marked “Needs Vote” on Discogs; details may be incomplete.")
            : nil
        let uncheckedNote = uncheckedCount > 0
            ? String(localized: "Records not checked yet: \(uncheckedCount). They may carry this version too.")
            : nil
        let notes = [uncheckedNote, streamNote, needsVoteNote].compactMap(\.self)

        switch releases.count {
        case 0:
            return .empty
        case 1:
            return PressingAmbiguity(candidateIDs: releases.map(\.id), differences: [], kind: .single, sentences: notes)
        case let count where count > self.maximumCompared:
            sentences.append(String(localized: "\(count) records carry this version. Filter by format or country, or pick the one you own."))
            sentences.append(contentsOf: notes)
            return PressingAmbiguity(candidateIDs: releases.map(\.id), differences: [], kind: .tooMany(count), sentences: sentences)
        default:
            break
        }

        let differences = self.differences(between: releases)
        let ambiguity = differences.first(where: { $0.kind.isPhysical })
        sentences.append(
            releases.count == 2
                ? String(localized: "Two pressings remain possible.")
                : String(localized: "\(releases.count) pressings remain possible.")
        )
        if let ambiguity {
            sentences.append(self.sentence(for: ambiguity.kind))
            sentences.append(self.detail(ambiguity, releases: releases))
        } else {
            sentences.append(String(localized: "Discogs lists nothing that tells these pressings apart."))
            sentences.append(String(localized: "The sleeve, the label or the runout of your copy may."))
        }
        sentences.append(contentsOf: notes)
        return PressingAmbiguity(
            candidateIDs: releases.map(\.id),
            differences: differences,
            kind: ambiguity == nil ? .samePressingInfo : .distinguishable,
            sentences: sentences
        )
    }

    static func differences(between releases: [DiscogsRelease]) -> [PressingDifference] {
        let notStated = String(localized: "Not stated")
        let whiteLabel = String(localized: "White label")
        let printedLabel = String(localized: "Printed label")
        let shared = releases.map { Set($0.formatDescriptions) }.reduce(Set(releases.first?.formatDescriptions ?? [])) { $0.intersection($1) }
        var result: [PressingDifference] = []
        for kind in PressingDifference.Kind.allCases {
            var values: [Int: String] = [:]
            for release in releases {
                let value: String = switch kind {
                case .whiteLabel:
                    release.isWhiteLabel ? whiteLabel : printedLabel
                case .colour:
                    release.colourText ?? notStated
                case .catno:
                    release.catalogNumbers.sorted().joined(separator: ", ")
                case .barcode:
                    release.normalizedBarcodes.sorted().joined(separator: ", ")
                case .runout:
                    release.runouts.first?.value ?? notStated
                case .country:
                    release.country ?? notStated
                case .year:
                    release.yearText ?? notStated
                case .formatDescription:
                    release.formatDescriptions.filter { !shared.contains($0) }.joined(separator: ", ")
                case .notes:
                    String((release.notes ?? "").prefix(120))
                }
                values[release.id] = value
            }
            let distinct = Set(values.values)
            guard distinct.count > 1 else { continue }
            if kind == .runout || kind == .barcode, values.values.contains(where: { $0 == notStated || $0.isEmpty }) {
                if values.values.allSatisfy({ $0 == notStated || $0.isEmpty }) {
                    continue
                }
            }
            result.append(PressingDifference(kind: kind, values: values))
        }
        return result.sorted { $0.kind < $1.kind }
    }

    private static func sentence(for kind: PressingDifference.Kind) -> String {
        switch kind {
        case .whiteLabel: String(localized: "A photo of the label tells them apart.")
        case .colour: String(localized: "The vinyl colour tells them apart.")
        case .catno: String(localized: "The catalogue number on the sleeve or label tells them apart.")
        case .barcode: String(localized: "The barcode tells them apart.")
        case .runout: String(localized: "The runout etching tells them apart.")
        default: String(localized: "Discogs lists nothing that tells these pressings apart.")
        }
    }

    private static func detail(_ difference: PressingDifference, releases: [DiscogsRelease]) -> String {
        releases.compactMap { release -> String? in
            guard let value = difference.values[release.id] else { return nil }
            let name = [release.catalogNumbers.first, release.yearText, release.country].compactMap(\.self).joined(separator: " · ")
            return "\(name): \(value)"
        }
        .joined(separator: " — ")
    }
}
