import SwiftUI

enum DigFindSort: String, CaseIterable, Identifiable {
    case newest
    case revisit
    case artist
    case lastHeard

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .newest: String(localized: "Newest")
        case .revisit: String(localized: "Revisit date")
        case .artist: String(localized: "Artist")
        case .lastHeard: String(localized: "Last heard")
        }
    }
}

struct DigFindQuery: Hashable {
    var filter: DigFindFilter = .all
    var source: DigSource?
    var use: DigUse?
    var crateID: UUID?
    var text = ""
    var sort: DigFindSort = .newest

    func apply(to finds: [DigFind], crates: [DigCrate], now: Date) -> [DigFind] {
        let crateFindIDs = self.crateID.flatMap { id in crates.first { $0.id == id } }.map { Set($0.entries.map(\.findID)) }
        let needle = DigIdentity.normalize(self.text)
        let filtered = finds.filter { find in
            guard self.filter.matches(find, at: now) else { return false }
            if let source, find.firstSighting?.source != source, !find.sightings.contains(where: { $0.source == source }) {
                return false
            }
            if let use, !find.uses.contains(use) {
                return false
            }
            if let crateFindIDs, !crateFindIDs.contains(find.id) {
                return false
            }
            if !needle.isEmpty, !DiggingMemoryStore.searchText(for: find, includeNotes: true).contains(needle) {
                return false
            }
            return true
        }
        switch self.sort {
        case .newest:
            return filtered.sorted { $0.createdAt > $1.createdAt }
        case .revisit:
            return filtered.sorted { ($0.revisitAfter ?? .distantFuture) < ($1.revisitAfter ?? .distantFuture) }
        case .artist:
            return filtered.sorted {
                ($0.subject.artist ?? "").localizedStandardCompare($1.subject.artist ?? "") == .orderedAscending
            }
        case .lastHeard:
            return filtered.sorted { $0.lastHeardAt > $1.lastHeardAt }
        }
    }
}

struct DiggingFindsView: View {
    let host: DiggingHost

    @Environment(PlayerService.self) private var playerService
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    @State private var store = DiggingMemoryStore.shared
    @State private var query = DigFindQuery()
    @State private var selection: Set<UUID> = []
    @State private var showsInspector = false

    var body: some View {
        let now = Date()
        let finds = self.query.apply(to: self.store.finds, crates: self.store.crates, now: now)

        VStack(spacing: 0) {
            self.header(resultCount: finds.count)
            Divider()
            if self.store.finds.isEmpty {
                self.emptyState
            } else if finds.isEmpty {
                ContentUnavailableView.search(text: self.query.text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                self.list(finds)
            }
        }
        .searchable(text: self.$query.text, placement: .toolbar, prompt: String(localized: "Search finds"))
        .inspector(isPresented: self.$showsInspector) {
            Group {
                if let id = self.selection.first, self.selection.count == 1, self.store.find(id: id) != nil {
                    DigFindInspector(findID: id)
                } else {
                    ContentUnavailableView(
                        String(localized: "Select a find"),
                        systemImage: "tray.full",
                        description: Text(String(localized: "Choose one find to see where you heard it and why you kept it."))
                    )
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
        }
        .onChange(of: self.selection) { _, newValue in
            if newValue.count == 1 {
                self.showsInspector = true
            }
        }
        .navigationTitle(String(localized: "Finds"))
    }

    private func header(resultCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Finds"))
                        .font(.system(size: 28, weight: .bold))
                    Text(String(localized: "\(self.store.finds.count) finds · \(self.store.inboxCount) to relisten · \(self.store.crates.count) crates"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                self.headerActions
            }

            if let loadError = self.store.loadError {
                self.errorBanner(loadError)
            } else if self.store.isReadOnly {
                Label(DiggingMemoryStore.StoreError.readOnly.localizedDescription, systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            if self.store.dueCount > 0, self.query.filter != .due {
                Button {
                    self.query.filter = .due
                } label: {
                    Label(String(localized: "\(self.store.dueCount) finds are due to revisit"), systemImage: "calendar.badge.clock")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .compatGlass(interactive: true, tint: .orange.opacity(0.25), in: .capsule)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(DigFindFilter.allCases) { filter in
                        DigChip(
                            title: self.chipTitle(filter),
                            isSelected: self.query.filter == filter
                        ) {
                            self.query.filter = filter
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: 10) {
                self.sourceMenu
                self.useMenu
                self.crateMenu
                Spacer()
                Picker(String(localized: "Sort"), selection: self.$query.sort) {
                    ForEach(DigFindSort.allCases) { sort in
                        Text(sort.displayName).tag(sort)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                Text(String(localized: "\(resultCount) shown"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var headerActions: some View {
        HStack(spacing: 8) {
            Menu {
                Button(String(localized: "Export all as JSON…")) {
                    DiggingFileTransfer.export(scope: .all, format: .json, suggestedName: DiggingFileTransfer.exportFileName("digging-memory"))
                }
                Button(String(localized: "Export all as CSV…")) {
                    DiggingFileTransfer.export(scope: .all, format: .csv, suggestedName: DiggingFileTransfer.exportFileName("digging-finds"))
                }
                Divider()
                Button(String(localized: "Import…")) {
                    DiggingFileTransfer.importWithConfirmation()
                }
            } label: {
                Label(String(localized: "Export or import"), systemImage: "square.and.arrow.up.on.square")
            }
            .menuStyle(.button)
            .fixedSize()

            Button {
                self.showsInspector.toggle()
            } label: {
                Label(String(localized: "Inspector"), systemImage: "sidebar.right")
            }
            .help(String(localized: "Show or hide the find details"))
        }
        .labelStyle(.iconOnly)
        .controlSize(.regular)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button(String(localized: "Reveal in Finder")) {
                DiggingFileTransfer.revealInFinder(self.store.fileURL)
            }
            if self.store.hasBackup {
                Button(String(localized: "Restore backup")) {
                    do {
                        try self.store.restoreBackup()
                    } catch {
                        UndoToastCenter.shared.showError(error.localizedDescription)
                    }
                }
            }
            if !self.store.isReadOnly {
                Button(String(localized: "Keep current memory")) {
                    self.store.keepCurrentMemory()
                }
            }
        }
        .padding(10)
        .background(.red.opacity(0.12), in: .rect(cornerRadius: 8))
    }

    private func chipTitle(_ filter: DigFindFilter) -> String {
        let now = Date()
        let count = self.store.finds.count(where: { filter.matches($0, at: now) })
        return "\(filter.displayName) \(count)"
    }

    private var sourceMenu: some View {
        Menu {
            Button(String(localized: "Any source")) { self.query.source = nil }
            Divider()
            ForEach([DigSource.youtubeMusic, .youtube, .bandcamp, .manual], id: \.self) { source in
                Button {
                    self.query.source = source
                } label: {
                    Label(source.displayName, systemImage: source.systemImage)
                }
            }
        } label: {
            Text(self.query.source?.displayName ?? String(localized: "Source"))
        }
        .fixedSize()
    }

    private var useMenu: some View {
        Menu {
            Button(String(localized: "Any use")) { self.query.use = nil }
            Divider()
            ForEach(DigUse.allCases, id: \.self) { use in
                Button(use.displayName) { self.query.use = use }
            }
        } label: {
            Text(self.query.use?.displayName ?? String(localized: "Use"))
        }
        .fixedSize()
    }

    private var crateMenu: some View {
        Menu {
            Button(String(localized: "Any crate")) { self.query.crateID = nil }
            Divider()
            ForEach(self.store.crates) { crate in
                Button(crate.name) { self.query.crateID = crate.id }
            }
        } label: {
            Text(self.query.crateID.flatMap { self.store.crate(id: $0)?.name } ?? String(localized: "Crate"))
        }
        .fixedSize()
        .disabled(self.store.crates.isEmpty)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(String(localized: "No finds yet"), systemImage: "tray")
        } description: {
            Text(String(localized: "Press ♥ in the player bar, or right-click a card, to save what you hear with where you heard it."))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ finds: [DigFind]) -> some View {
        List(selection: self.$selection) {
            ForEach(finds) { find in
                DigFindRow(find: find) {
                    self.play(find)
                }
                .tag(find.id)
            }
        }
        .listStyle(.inset)
        .accessibilityIdentifier(AccessibilityID.Digging.findsList)
        .contextMenu(forSelectionType: UUID.self) { ids in
            self.bulkMenu(ids)
        } primaryAction: { ids in
            guard let id = ids.first, let find = self.store.find(id: id) else { return }
            self.play(find)
        }
        .onDeleteCommand {
            self.confirmDelete(self.selection)
        }
    }

    @ViewBuilder
    private func bulkMenu(_ ids: Set<UUID>) -> some View {
        if !ids.isEmpty {
            if ids.count == 1, let id = ids.first, let find = self.store.find(id: id) {
                Button(String(localized: "Play from where I heard it")) {
                    self.play(find)
                }
                Button(String(localized: "Edit…")) {
                    DiggingCaptureController.shared.openEditor(id)
                }
                if find.subject.supportsVersionCheck {
                    Button(String(localized: "Which record?")) {
                        VersionCheckPresenter.shared.present(VersionCheckRequest(find: find))
                    }
                }
                Divider()
            }
            Button(String(localized: "Mark kept")) {
                self.updateAll(ids) { $0.verdict = .kept }
            }
            Button(String(localized: "Mark to relisten")) {
                self.updateAll(ids) { $0.verdict = .toRelisten }
            }
            Button(String(localized: "Pass")) {
                self.updateAll(ids) { $0.verdict = .passed }
            }
            Button(String(localized: "Want")) {
                self.updateAll(ids) { $0.acquisition = .wanted }
            }
            Button(String(localized: "Mark owned")) {
                self.updateAll(ids) { $0.acquisition = .owned }
            }
            Menu(String(localized: "Add to crate")) {
                ForEach(self.store.activeCrates) { crate in
                    Button(crate.name) {
                        self.store.add(findIDs: Array(ids), toCrate: crate.id)
                    }
                }
                if !self.store.activeCrates.isEmpty {
                    Divider()
                }
                Button(String(localized: "New crate")) {
                    if let crateID = self.store.createCrate(name: String(localized: "New crate")) {
                        self.store.add(findIDs: Array(ids), toCrate: crateID)
                    }
                }
            }
            Divider()
            Button(String(localized: "Export selection as JSON…")) {
                DiggingFileTransfer.export(scope: .finds(ids), format: .json, suggestedName: DiggingFileTransfer.exportFileName("digging-finds"))
            }
            Button(String(localized: "Export selection as CSV…")) {
                DiggingFileTransfer.export(scope: .finds(ids), format: .csv, suggestedName: DiggingFileTransfer.exportFileName("digging-finds"))
            }
            Divider()
            Button(String(localized: "Delete…"), role: .destructive) {
                self.confirmDelete(ids)
            }
        }
    }

    private func updateAll(_ ids: Set<UUID>, _ body: (inout DigFind) -> Void) {
        for id in ids {
            self.store.update(id, body)
        }
    }

    private func confirmDelete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let confirmed = DiggingFileTransfer.confirmDelete(
            title: String(localized: "Delete \(ids.count) finds?"),
            message: String(localized: "Their notes, sightings and crate places are removed too. This can't be undone.")
        )
        guard confirmed else { return }
        self.store.deleteFinds(ids)
        self.selection.subtract(ids)
    }

    private func play(_ find: DigFind) {
        DiggingPlayback.play(find, store: self.store, playerService: self.playerService, youtubePlayer: self.youtubePlayer)
    }
}

struct DigFindRow: View {
    let find: DigFind
    let play: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            DigFindArtwork(find: self.find, size: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(self.find.subject.displayTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let artist = self.find.subject.artist, !artist.isEmpty {
                    Text(artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let pin = self.find.pinnedRelease {
                    PinnedReleaseBadge(pin: pin, compact: true)
                }
            }
            .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)

            if let sighting = self.find.firstSighting {
                HStack(spacing: 6) {
                    Image(systemName: sighting.source.systemImage)
                        .foregroundStyle(.secondary)
                    Text(DigFormatting.heardLine(sighting))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                    if let position = sighting.positionSeconds {
                        Button(DigFormatting.timestamp(position), action: self.play)
                            .buttonStyle(.borderless)
                            .monospacedDigit()
                            .help(String(localized: "Play from where you heard it"))
                    }
                    if self.find.sightings.count > 1 {
                        Text(verbatim: "×\(self.find.sightings.count)")
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 11))
                .frame(maxWidth: 260, alignment: .leading)
            }

            if !self.find.uses.isEmpty {
                Text(self.find.uses.map(\.displayName).sorted().joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 140, alignment: .leading)
            }

            DigStatusBadges(find: self.find)
                .frame(width: 70, alignment: .trailing)

            if let price = self.find.purchase.maxPrice {
                Text(price.formatted)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Text(self.find.createdAt, format: .dateTime.day().month(.abbreviated))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(width: 56, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .opacity(self.find.verdict == .passed ? 0.55 : 1)
    }
}
