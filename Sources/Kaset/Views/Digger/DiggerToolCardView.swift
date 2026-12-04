import AppKit
import DiggerKit
import SwiftUI

struct DiggerToolCardView: View {
    let entry: DiggerActivityEntry
    let engine: DiggerEngineKind

    private static let visibleRows = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(verbatim: self.entry.tool)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                Text(verbatim: self.entry.origin.badgeText)
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(BandcampStyle.accent.opacity(0.18), in: .capsule)
                Spacer(minLength: 0)
                if self.entry.isRunning {
                    ProgressView()
                        .controlSize(.mini)
                }
                self.undoControl
            }
            if !self.entry.argumentsSummary.isEmpty {
                Text(verbatim: self.entry.argumentsSummary)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let envelope = self.entry.envelope {
                if let error = envelope.error {
                    Text(verbatim: Self.displayMessage(for: error))
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                } else if let tool = self.entry.knownTool, let result = envelope.result,
                          let payload = DiggerToolPayload(tool: tool, result: result)
                {
                    self.content(payload)
                }
            }
        }
        .padding(10)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
    }

    @ViewBuilder
    private var undoControl: some View {
        let log = DiggerActivityLog.shared
        if log.isUndone(self.entry.id) {
            Text(String(localized: "Undone"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        } else if log.canUndo(self.entry.id) {
            Button(String(localized: "Undo")) {
                Task { @MainActor in
                    do {
                        try await log.undo(self.entry.id)
                    } catch {
                        UndoToastCenter.shared.showError(error.localizedDescription)
                    }
                }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 10, weight: .semibold))
            .help(log.undoMessages[self.entry.id] ?? "")
            .accessibilityIdentifier("diggerActivity.undo.\(self.entry.id.uuidString)")
        }
    }

    static func displayMessage(for error: DiggerToolError) -> String {
        switch error.code {
        case DiggerToolError.Code.notBandcampURL:
            String(localized: "Only https Bandcamp addresses work (bandcamp.com or *.bandcamp.com).")
        case DiggerToolError.Code.musicDisabled:
            String(localized: "YouTube Music is turned off in App Mode settings.")
        case DiggerToolError.Code.nothingPlaying:
            String(localized: "Nothing is playing. Give an artist and a title, or a Bandcamp URL.")
        case DiggerToolError.Code.unknownTool:
            String(localized: "DIGGER asked for a tool that doesn't exist.")
        case DiggerToolError.Code.missingArgument, DiggerToolError.Code.invalidArgument:
            String(localized: "DIGGER sent incomplete or invalid arguments.") + " " + error.message
        case DiggerToolError.Code.invalidJSON:
            String(localized: "DIGGER sent arguments that aren't valid JSON.")
        default:
            error.message
        }
    }

    private var origin: DiggerOrigin {
        .panel(self.engine)
    }

    @ViewBuilder
    private func content(_ payload: DiggerToolPayload) -> some View {
        switch payload {
        case let .releases(list):
            self.releaseRows(list.releases)
        case let .artist(artist):
            Text(verbatim: [artist.name, artist.location].compactMap(\.self).joined(separator: " · "))
                .font(.system(size: 12, weight: .semibold))
            self.releaseRows(artist.releases)
        case let .similar(similar):
            self.releaseRows(similar.releases)
            if !similar.artistsAndLabels.isEmpty {
                Text(String(localized: "Similar artists & labels"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                self.releaseRows(similar.artistsAndLabels)
            }
        case let .releaseDetail(detail):
            DiggerReleaseRow(
                release: DiggerRelease(kind: .album, title: detail.title, artist: detail.artist, url: detail.url, artURL: detail.artURL),
                origin: self.origin
            )
            let formats = detail.formats.map { [$0.name, $0.price].compactMap(\.self).joined(separator: " ") }
            if !formats.isEmpty {
                Text(verbatim: formats.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        case let .vinyl(vinyl):
            DiggerVinylResultView(vinyl: vinyl)
        case let .songs(list):
            ForEach(list.songs.prefix(Self.visibleRows), id: \.videoId) { song in
                DiggerSongRow(song: song, origin: self.origin)
            }
        case let .nowPlaying(playing):
            Text(verbatim: DiggerContextText.handoffText(nowPlaying: playing, page: DiggerPage(source: ""), date: self.entry.date))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(3)
        case let .page(page):
            Text(verbatim: [page.source, page.section, page.title, page.bandcampURL].compactMap(\.self).joined(separator: " · "))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        case let .action(action):
            let statusText = DiggerDiggingCardContent.actionStatusText(action.status)
            Text(verbatim: [statusText ?? action.status, action.title, action.artist, statusText == nil ? action.message : nil].compactMap(\.self).joined(separator: " · "))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        default:
            DiggerDiggingCardContent(payload: payload, origin: self.origin, visibleRows: Self.visibleRows)
        }
    }

    @ViewBuilder
    private func releaseRows(_ releases: [DiggerRelease]) -> some View {
        ForEach(Array(releases.prefix(Self.visibleRows).enumerated()), id: \.offset) { _, release in
            DiggerReleaseRow(release: release, origin: self.origin)
        }
        if releases.count > Self.visibleRows {
            Text(verbatim: "+\(releases.count - Self.visibleRows)")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }
}

struct DiggerReleaseRow: View {
    let release: DiggerRelease
    let origin: DiggerOrigin

    var body: some View {
        HStack(spacing: 8) {
            BandcampArtwork(
                url: self.release.artURL.flatMap(URL.init(string:)),
                cornerRadius: self.isRelease ? 4 : 999,
                targetSize: CGSize(width: 96, height: 96)
            )
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: self.release.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                let detail = [self.release.artist, self.release.format, self.release.supportersText].compactMap(\.self)
                if !detail.isEmpty {
                    Text(verbatim: detail.joined(separator: " · "))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if self.isRelease {
                Button {
                    Task {
                        await DiggerToolbox.shared.execute(
                            tool: DiggerTool.playBandcamp.rawValue,
                            arguments: ["url": .string(self.release.url)],
                            origin: self.origin
                        )
                    }
                } label: {
                    Image(systemName: "play.fill")
                }
                .help(String(localized: "Play"))
            }
            Button {
                if let url = self.bandcampURL {
                    BandcampNavigator.shared.open(url)
                }
            } label: {
                Image(systemName: "arrow.up.right.square")
            }
            .help(String(localized: "Open"))
            .disabled(self.bandcampURL == nil)
            if self.isRelease {
                Button {
                    VinylFinderPresenter.shared.present(VinylQuery(
                        artist: self.release.artist ?? "",
                        title: self.release.title,
                        sourceURL: URL(string: self.release.url)
                    ))
                } label: {
                    Image(systemName: "record.circle")
                }
                .help(String(localized: "Where to buy"))
            }
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
    }

    private var isRelease: Bool {
        self.release.kind == .album || self.release.kind == .track
    }

    private var bandcampURL: URL? {
        try? DiggerBandcampURL.validate(self.release.url)
    }
}

struct DiggerSongRow: View {
    let song: DiggerSong
    let origin: DiggerOrigin

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: self.song.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(verbatim: [self.song.artist, self.song.album].compactMap(\.self).joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                self.run(.playMusic, ["videoIds": [.string(self.song.videoId)]])
            } label: {
                Image(systemName: "play.fill")
            }
            .help(String(localized: "Play"))
            Button {
                self.run(.queueMusic, ["videoIds": [.string(self.song.videoId)], "next": false])
            } label: {
                Image(systemName: "text.badge.plus")
            }
            .help(String(localized: "Queue"))
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
    }

    private func run(_ tool: DiggerTool, _ arguments: DiggerJSON) {
        Task {
            await DiggerToolbox.shared.execute(tool: tool.rawValue, arguments: arguments, origin: self.origin)
        }
    }
}

struct DiggerVinylResultView: View {
    let vinyl: DiggerVinyl

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(self.vinyl.query.artist) – \(self.vinyl.query.title)")
                .font(.system(size: 12, weight: .semibold))
            if let error = self.vinyl.discogs.error {
                Text(verbatim: error)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            ForEach(self.vinyl.discogs.pressings.prefix(5), id: \.id) { pressing in
                self.row(
                    title: pressing.title,
                    detail: [pressing.labels.first, pressing.catalogNumber, pressing.year, pressing.country, Self.price(pressing)]
                        .compactMap(\.self).joined(separator: " · "),
                    url: pressing.marketplaceURL ?? pressing.url
                )
            }
            ForEach(self.vinyl.shops.filter { $0.status == .offers }, id: \.shop) { shop in
                ForEach(shop.offers.prefix(3), id: \.url) { offer in
                    self.row(
                        title: "\(shop.shop): \(offer.title)",
                        detail: [offer.artist, offer.format, offer.price].compactMap(\.self).joined(separator: " · "),
                        url: offer.url
                    )
                }
            }
        }
    }

    private static func price(_ pressing: DiggerVinyl.Pressing) -> String? {
        guard let price = pressing.lowestPrice, let currency = pressing.currency else { return nil }
        return price.formatted(.currency(code: currency))
    }

    private func row(title: String, detail: String, url: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button(String(localized: "Open seller page")) {
                if let link = URL(string: url), link.scheme == "https" {
                    NSWorkspace.shared.open(link)
                }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 10))
        }
    }
}
