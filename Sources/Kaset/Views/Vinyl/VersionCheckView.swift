import SwiftUI

struct VersionCheckView: View {
    @State private var model: VersionCheckModel
    @State private var tokenStore = DiscogsTokenStore.shared
    @State private var wantlist = DiscogsWantlistController.shared
    @State private var pendingConfirmation: PendingConfirmation?
    @AppStorage(DiscogsWantlistSettings.enabledKey) private var wantlistEnabled = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private enum PendingConfirmation: Identifiable {
        case pinOtherVersion(VersionMatch, wants: Bool)
        case replace(VersionMatch, old: DigPinnedRelease, wants: Bool)
        case remove(DigPinnedRelease)

        var id: String {
            switch self {
            case let .pinOtherVersion(match, _): "other-\(match.id)"
            case let .replace(match, _, _): "replace-\(match.id)"
            case let .remove(pin): "remove-\(pin.releaseID)"
            }
        }
    }

    init(model: VersionCheckModel) {
        self._model = State(initialValue: model)
    }

    init(request: VersionCheckRequest) {
        self._model = State(initialValue: VersionCheckModel(request: request))
    }

    var body: some View {
        VStack(spacing: 0) {
            self.header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    self.content
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .safeAreaInset(edge: .bottom) {
            self.bottomBar
        }
        .frame(minWidth: 720, idealWidth: 800, minHeight: 600, idealHeight: 760)
        .task {
            self.tokenStore.loadIfNeeded()
            guard !self.model.hasSearched, !self.model.isLoading else { return }
            await self.model.search()
        }
        .onChange(of: self.model.formatFilter) {
            Task {
                await self.model.reloadVersionsForFormat()
            }
        }
        .confirmationDialog(
            self.confirmationTitle,
            isPresented: Binding(get: { self.pendingConfirmation != nil }, set: {
                if !$0 {
                    self.pendingConfirmation = nil
                }
            }),
            titleVisibility: .visible,
            presenting: self.pendingConfirmation
        ) { pending in
            switch pending {
            case let .pinOtherVersion(match, wants), let .replace(match, _, wants):
                Button(wants ? String(localized: "Pin and add to wantlist") : String(localized: "Pin")) {
                    self.commit(match, wants: wants)
                }
            case .remove:
                Button(String(localized: "Remove"), role: .destructive) {
                    self.model.removePin()
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "opticaldisc")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(BandcampStyle.accent)
            TextField(String(localized: "Artist"), text: Binding(get: { self.model.artist }, set: { self.model.artist = String($0.prefix(200)) }))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 200)
                .onSubmit(self.runSearch)
            TextField(String(localized: "Title"), text: self.$model.title)
                .textFieldStyle(.roundedBorder)
                .onSubmit(self.runSearch)
                .help(String(localized: "Include the version in brackets, for example (Original Mix) or (Dub)"))
            if let line = self.lengthLine {
                Text(line)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            Button(String(localized: "Search"), action: self.runSearch)
                .keyboardShortcut(.defaultAction)
                .disabled(self.model.artist.trimmingCharacters(in: .whitespaces).isEmpty && self.model.title.trimmingCharacters(in: .whitespaces).isEmpty)
            Button(String(localized: "Done")) {
                self.dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(16)
    }

    private var lengthLine: String? {
        let source = self.model.request.source.displayName
        guard let duration = self.model.duration, duration > 0 else { return source }
        return "\(VersionMatchReason.clock(duration)) · \(source)"
    }

    @ViewBuilder
    private var content: some View {
        if self.model.needsToken || !self.tokenStore.hasToken {
            self.tokenEmptyState
        } else {
            self.summaryCard
            if self.showsCompare {
                PressingCompareView(releases: self.compareReleases)
            }
            self.filterRow
            if self.model.isLoading, self.model.groups.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else if let error = self.model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            } else if self.model.hasNothingFound {
                self.nothingFound
            } else {
                self.groupsList
            }
            Text(String(localized: "Kaset never buys anything. Every link opens Discogs in your browser."))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var tokenEmptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Connect Discogs to check which records carry this version."))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                SettingsLink {
                    Text(String(localized: "Open Settings → Digging"))
                }
                Button(String(localized: "Search on Discogs")) {
                    self.open(self.model.discogsWebSearchURL)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 10))
    }

    private var nothingFound: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Discogs has no release with this track by this artist."))
                .foregroundStyle(.secondary)
            Button(String(localized: "Search on Discogs")) {
                self.open(self.model.discogsWebSearchURL)
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(self.model.headline)
                    .font(.system(size: 15, weight: .semibold))
                if self.model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            ForEach(Array(self.model.ambiguity.sentences.enumerated()), id: \.offset) { _, sentence in
                Text(sentence)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if self.model.rateLimitedRemaining > 0 {
                HStack(spacing: 8) {
                    Label(
                        String(localized: "Discogs asked to slow down. \(self.model.rateLimitedRemaining) records not checked yet."),
                        systemImage: "tortoise"
                    )
                    .font(.callout)
                    .foregroundStyle(.orange)
                    Button(String(localized: "Try again")) {
                        Task {
                            await self.model.retry()
                        }
                    }
                    .disabled(self.model.isLoading)
                }
            }
            if let pin = self.model.pinnedRelease {
                HStack(spacing: 8) {
                    PinnedReleaseBadge(pin: pin)
                    if self.model.pinMissingOnDiscogs {
                        Text(String(localized: "This release is no longer on Discogs"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Button(String(localized: "Change")) {
                        self.model.selectedReleaseID = nil
                    }
                    .buttonStyle(.link)
                    Button(String(localized: "Remove")) {
                        self.pendingConfirmation = .remove(pin)
                    }
                    .buttonStyle(.link)
                }
            }
            DiscogsAttribution(url: self.attributionURL)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .compatGlass(in: .rect(cornerRadius: 14))
    }

    private var attributionURL: URL? {
        self.model.groups.first(where: { $0.master != nil })?.master?.pageURL ?? self.model.discogsWebSearchURL
    }

    private var filterRow: some View {
        HStack(spacing: 12) {
            Picker(String(localized: "Format"), selection: self.$model.formatFilter) {
                ForEach(VersionFormatFilter.allCases) { filter in
                    Text(filter.title).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 300)
            Toggle(String(localized: "Show other versions"), isOn: self.$model.showOtherVersions)
                .toggleStyle(.checkbox)
            Spacer()
            Picker(String(localized: "Sort"), selection: self.$model.sortOrder) {
                ForEach(VersionSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .fixedSize()
        }
    }

    private var groupsList: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            ForEach(self.model.groups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    self.groupHeader(group)
                    ForEach(self.model.visibleMatches(in: group)) { match in
                        VersionCandidateRow(
                            match: match,
                            isSelected: self.model.selectedReleaseID == match.id,
                            isCompared: self.model.compareIDs.contains(match.id),
                            isPinned: self.model.pinnedRelease?.releaseID == match.id,
                            onSelect: { self.model.selectedReleaseID = match.id },
                            onCheck: {
                                Task {
                                    await self.model.check(match.id)
                                }
                            },
                            onToggleCompare: {
                                if self.model.compareIDs.contains(match.id) {
                                    self.model.compareIDs.remove(match.id)
                                } else {
                                    self.model.compareIDs.insert(match.id)
                                }
                            }
                        )
                        Divider()
                    }
                    let hidden = self.model.hiddenOtherVersions(in: group)
                    if !hidden.isEmpty {
                        Text(String(localized: "Also on this master: \(hidden.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value))" }.joined(separator: ", "))"))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    if group.uncheckedCount > 1 {
                        Button(String(localized: "Check \(min(group.uncheckedCount, VersionCheckModel.releaseBudget)) more")) {
                            Task {
                                await self.model.checkMore()
                            }
                        }
                        .controlSize(.small)
                        .disabled(self.model.isLoading)
                    }
                }
            }
        }
    }

    private func groupHeader(_ group: VersionCandidateGroup) -> some View {
        HStack(spacing: 8) {
            if group.masterID == nil {
                Text(String(localized: "Not linked to a master on Discogs"))
                    .font(.headline)
            } else {
                Text(group.title)
                    .font(.headline)
                if let year = group.master?.year {
                    Text(verbatim: "· \(year)")
                        .foregroundStyle(.secondary)
                }
                if let total = group.totalVersionsText {
                    Text(total)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let url = group.master?.pageURL {
                    Button {
                        self.open(url)
                    } label: {
                        Label(String(localized: "Open master on Discogs"), systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                if let match = self.model.selectedMatch {
                    Text(match.detailLine)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text(match.verdict.title)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(String(localized: "Select the record you own or want"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if self.wantlistEnabled || self.model.request.purpose == .want {
                    Button(String(localized: "Add to Discogs wantlist")) {
                        self.choose(wants: true)
                    }
                    .disabled(self.model.selectedMatch == nil || self.isAddingSelected)
                    .modifier(ProminentIf(isProminent: self.model.request.purpose == .want))
                }
                if self.model.request.purpose == .check {
                    Button(self.model.findID == nil && self.model.request.candidate == nil
                        ? String(localized: "Pin to this track")
                        : String(localized: "Pin to memory"))
                    {
                        self.choose(wants: false)
                    }
                    .compatGlassProminentButton()
                    .disabled(self.model.selectedMatch == nil)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .compatGlass(in: .capsule)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var isAddingSelected: Bool {
        guard let id = self.model.selectedReleaseID else { return false }
        return self.wantlist.pendingReleaseIDs.contains(id)
    }

    private var showsCompare: Bool {
        if self.compareReleases.count >= 2 {
            return true
        }
        return false
    }

    private var compareReleases: [DiscogsRelease] {
        let matches = self.model.checkedMatches
        if self.model.compareIDs.count >= 2 {
            return matches.filter { self.model.compareIDs.contains($0.id) }.compactMap(\.release)
        }
        switch self.model.ambiguity.kind {
        case .distinguishable, .samePressingInfo:
            let ids = self.model.ambiguity.candidateIDs
            return ids.compactMap { id in matches.first { $0.id == id }?.release }
        default:
            return []
        }
    }

    private var confirmationTitle: String {
        switch self.pendingConfirmation {
        case .pinOtherVersion:
            String(localized: "This record doesn't carry the version you heard. Pin it anyway?")
        case let .replace(match, old, _):
            String(localized: "Replace \(old.shortLine) with \(Self.shortLine(match))?")
        case .remove:
            String(localized: "Remove the pinned record?")
        case nil:
            ""
        }
    }

    private func choose(wants: Bool) {
        guard let match = self.model.selectedMatch else { return }
        if !match.verdict.carriesVersion {
            self.pendingConfirmation = .pinOtherVersion(match, wants: wants)
            return
        }
        if let old = self.model.pinnedRelease, old.releaseID != match.id {
            self.pendingConfirmation = .replace(match, old: old, wants: wants)
            return
        }
        self.commit(match, wants: wants)
    }

    private func commit(_ match: VersionMatch, wants: Bool) {
        if wants {
            self.wantlist.want(match: match, in: self.model)
            self.dismiss()
            return
        }
        let snapshot = self.model.findID.flatMap(self.model.store.find(id:))
        guard let findID = self.model.pin(match) else {
            UndoToastCenter.shared.showError(DiggingMemoryStore.StoreError.readOnly.localizedDescription)
            return
        }
        let store = self.model.store
        UndoToastCenter.shared.show(
            String(localized: "Pinned \(Self.shortLine(match)) to your find"),
            systemImage: "pin.fill",
            undo: {
                store.restore(findID, to: snapshot)
            }
        )
        self.dismiss()
    }

    private static func shortLine(_ match: VersionMatch) -> String {
        let line = match.release?.shortLine ?? ""
        return line.isEmpty ? "#\(match.id)" : line
    }

    private func runSearch() {
        Task {
            await self.model.search()
        }
    }

    private func open(_ url: URL?) {
        guard let url else { return }
        self.openURL(url)
    }
}

private struct ProminentIf: ViewModifier {
    let isProminent: Bool

    func body(content: Content) -> some View {
        if self.isProminent {
            content.compatGlassProminentButton()
        } else {
            content
        }
    }
}
