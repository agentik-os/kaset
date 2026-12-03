import SwiftUI

struct VinylWatchListView: View {
    @State private var service = VinylWatchService.shared
    @State private var tokenStore = DiscogsTokenStore.shared
    @State private var query = ""
    @State private var kind: VinylWatch.Kind = .label
    @State private var results: [DiscogsEntity] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all
        case new
        case represses

        var id: String {
            self.rawValue
        }

        var label: String {
            switch self {
            case .all: String(localized: "All")
            case .new: String(localized: "New")
            case .represses: String(localized: "Represses")
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !self.tokenStore.hasToken {
                    self.connectPrompt
                } else {
                    self.addSection
                    if !self.service.watches.isEmpty {
                        self.watchesSection
                        self.feedSection
                    } else {
                        ContentUnavailableView(
                            String(localized: "Nothing watched yet"),
                            systemImage: "binoculars",
                            description: Text(String(localized: "Add a label or an artist to see their new vinyl and represses here."))
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                    }
                    DiscogsAttribution()
                }
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(String(localized: "Watch list"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task {
                        await self.service.check(watchIDs: nil)
                    }
                } label: {
                    Label(String(localized: "Check now"), systemImage: "arrow.clockwise")
                }
                .disabled(self.service.isChecking || self.service.watches.isEmpty || !self.tokenStore.hasToken)
                .help(String(localized: "Check now"))
            }
        }
        .task {
            self.tokenStore.loadIfNeeded()
            self.service.loadIfNeeded()
            if self.tokenStore.hasToken {
                await self.service.refreshIfStale()
            }
        }
    }

    private var connectPrompt: some View {
        ContentUnavailableView {
            Label(String(localized: "Connect Discogs"), systemImage: "binoculars")
        } description: {
            Text(String(localized: "The watch list follows labels and artists on Discogs. Add your Discogs token in Settings → Digging."))
        } actions: {
            SettingsLink {
                Text(String(localized: "Open Settings → Digging"))
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    private var addSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker(String(localized: "Type"), selection: self.$kind) {
                    ForEach(VinylWatch.Kind.allCases) { kind in
                        Label(kind.displayName, systemImage: kind.systemImage).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                TextField(
                    self.kind == .label ? String(localized: "Add a label (e.g. Perlon)") : String(localized: "Add an artist (e.g. Move D)"),
                    text: self.$query
                )
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 340)
                .onSubmit {
                    Task {
                        await self.search()
                    }
                }
                if self.isSearching {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            if let searchError {
                Label(searchError, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if !self.results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(self.results) { entity in
                        HStack(spacing: 10) {
                            BandcampArtwork(url: entity.thumbURL, cornerRadius: entity.kind == .artist ? 999 : 4, targetSize: CGSize(width: 96, height: 96))
                                .frame(width: 34, height: 34)
                            Text(entity.name)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            if self.service.isWatching(kind: entity.kind, discogsID: entity.id) {
                                Label(String(localized: "Watching"), systemImage: "checkmark")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            } else {
                                Button {
                                    Task {
                                        await self.service.add(entity)
                                        self.results = []
                                        self.query = ""
                                    }
                                } label: {
                                    Label(String(localized: "Watch"), systemImage: "binoculars")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 6)
                        Divider()
                    }
                }
                .frame(maxWidth: 560)
            }
        }
    }

    private var watchesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Watching"))
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(self.service.watches) { watch in
                        HStack(spacing: 6) {
                            Image(systemName: watch.kind.systemImage)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text(watch.name)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Button {
                                self.service.remove(watch)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(String(localized: "Stop watching"))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.12), in: .capsule)
                    }
                }
            }
        }
    }

    private var visibleFeed: [WatchedRelease] {
        switch self.filter {
        case .all: self.service.feed
        case .new: self.service.feed.filter(\.isNew)
        case .represses: self.service.feed.filter(\.isRepress)
        }
    }

    private var feedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(String(localized: "Latest vinyl"))
                    .font(.headline)
                Picker(String(localized: "Show"), selection: self.$filter) {
                    ForEach(Filter.allCases) { filter in
                        Text(filter.label).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if self.service.newCount > 0 {
                    Button(String(localized: "Mark all as seen")) {
                        self.service.markAllSeen()
                    }
                    .buttonStyle(.borderless)
                }
            }
            if let error = self.service.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if self.service.isChecking, self.service.feed.isEmpty {
                VStack(spacing: 4) {
                    ForEach(0 ..< 6, id: \.self) { _ in
                        BandcampRowSkeleton(thumbnailSize: 48)
                    }
                }
            } else if self.visibleFeed.isEmpty {
                Text(String(localized: "Nothing to show for this filter."))
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(self.visibleFeed) { release in
                        self.releaseRow(release)
                        Divider()
                    }
                }
            }
        }
    }

    private func releaseRow(_ release: WatchedRelease) -> some View {
        HStack(spacing: 12) {
            BandcampArtwork(url: release.thumbURL, cornerRadius: 4, targetSize: CGSize(width: 120, height: 120))
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text([release.artist, release.title].compactMap(\.self).joined(separator: " – "))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if release.isNew {
                        self.badge(String(localized: "NEW"), color: BandcampStyle.accent)
                    }
                    if release.isRepress {
                        self.badge(String(localized: "REPRESS"), color: .orange)
                    }
                }
                Text([release.label, release.catalogNumber, release.year.map(String.init)].compactMap(\.self).joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text([release.format, release.watchName].compactMap(\.self).joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                VinylFinderPresenter.shared.present(VinylQuery(
                    artist: release.artist ?? release.watchName,
                    title: release.title
                ))
            } label: {
                Label(String(localized: "Where to buy"), systemImage: "record.circle")
            }
            .buttonStyle(.bordered)
            if let pageURL = release.pageURL {
                Link(destination: pageURL) {
                    Image(systemName: "arrow.up.right.square")
                }
                .help(String(localized: "Open on Discogs"))
            }
        }
        .padding(.vertical, 8)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color, in: .capsule)
            .foregroundStyle(.white)
    }

    private func search() async {
        self.isSearching = true
        self.searchError = nil
        defer { self.isSearching = false }
        do {
            self.results = try await self.service.search(self.query, kind: self.kind)
            if self.results.isEmpty {
                self.searchError = String(localized: "No match on Discogs.")
            }
        } catch {
            self.searchError = error.localizedDescription
        }
    }
}
