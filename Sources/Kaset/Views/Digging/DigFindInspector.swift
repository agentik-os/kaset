import SwiftUI

struct DigFindInspector: View {
    let findID: UUID

    @Environment(PlayerService.self) private var playerService
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    @State private var store = DiggingMemoryStore.shared
    @State private var priceText = ""
    @AppStorage(VinylSettings.currencyKey) private var defaultCurrency = VinylSettings.defaultCurrency
    @AppStorage(DiscogsWantlistSettings.enabledKey) private var wantlistEnabled = false

    var body: some View {
        if let find = self.store.find(id: self.findID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    self.header(find)
                    self.toggles(find)
                    self.statusSection(find)
                    self.whySection
                    self.usesSection(find)
                    self.tagsSection(find)
                    self.revisitSection(find)
                    self.heardSection(find)
                    self.purchaseSection(find)
                    self.linksSection(find)
                    if find.isSuggestedByDigger || !find.diggerNotes.isEmpty {
                        self.diggerSection(find)
                    }
                    self.cratesSection(find)
                    Divider()
                    Button(String(localized: "Delete find…"), role: .destructive) {
                        self.delete(find)
                    }
                }
                .padding(16)
            }
            .accessibilityIdentifier(AccessibilityID.Digging.inspector)
            .task(id: self.findID) {
                self.priceText = find.purchase.maxPrice.map { DigCSVExporter.decimalString($0.amount) } ?? ""
            }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<DigFind, T>, default fallback: T) -> Binding<T> {
        Binding(
            get: { self.store.find(id: self.findID)?[keyPath: keyPath] ?? fallback },
            set: { value in self.store.update(self.findID) { $0[keyPath: keyPath] = value } }
        )
    }

    private func optionalText(_ keyPath: WritableKeyPath<DigFind, String?>) -> Binding<String> {
        Binding(
            get: { self.store.find(id: self.findID)?[keyPath: keyPath] ?? "" },
            set: { value in
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                self.store.update(self.findID) { $0[keyPath: keyPath] = trimmed.isEmpty ? nil : value }
            }
        )
    }

    private func header(_ find: DigFind) -> some View {
        HStack(alignment: .top, spacing: 12) {
            DigFindArtwork(find: find, size: 72)
            VStack(alignment: .leading, spacing: 4) {
                TextField(String(localized: "Title"), text: self.binding(\.subject.title, default: ""))
                    .font(.system(size: 15, weight: .semibold))
                    .textFieldStyle(.plain)
                TextField(String(localized: "Artist"), text: self.optionalText(\.subject.artist))
                    .textFieldStyle(.plain)
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Version (e.g. Original Mix, Dub)"), text: self.optionalText(\.subject.version))
                    .textFieldStyle(.plain)
                    .font(.callout)
                Text(find.subject.kind.displayName)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func toggles(_ find: DigFind) -> some View {
        HStack(spacing: 8) {
            DigChip(
                title: String(localized: "I like it"),
                systemImage: find.liked ? "heart.fill" : "heart",
                isSelected: find.liked
            ) {
                self.store.update(self.findID) { $0.liked.toggle() }
            }
            DigChip(
                title: String(localized: "I want to buy it"),
                systemImage: find.acquisition == .wanted ? "cart.fill" : "cart",
                isSelected: find.acquisition == .wanted
            ) {
                self.store.update(self.findID) { $0.acquisition = $0.acquisition == .wanted ? .none : .wanted }
            }
        }
    }

    private func statusSection(_ find: DigFind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(String(localized: "Verdict"), selection: self.binding(\.verdict, default: .toRelisten)) {
                ForEach(DigVerdict.allCases, id: \.self) { verdict in
                    Text(verdict.displayName).tag(verdict)
                }
            }
            .pickerStyle(.segmented)
            Picker(String(localized: "Acquisition"), selection: self.binding(\.acquisition, default: .none)) {
                ForEach(DigAcquisition.allCases, id: \.self) { acquisition in
                    Text(acquisition.displayName).tag(acquisition)
                }
            }
            .pickerStyle(.segmented)
            if find.acquisition != .owned, let key = find.subject.ids.bandcampTralbumKey, BandcampAccount.shared.collectionKeys.contains(key) {
                HStack {
                    Label(String(localized: "In your Bandcamp purchases"), systemImage: "checkmark.seal")
                        .font(.caption)
                    Spacer()
                    Button(String(localized: "Mark owned")) {
                        self.store.update(self.findID) { $0.acquisition = .owned }
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var whySection: some View {
        self.section(String(localized: "Why I like it")) {
            TextEditor(text: self.binding(\.why, default: ""))
                .font(.callout)
                .frame(minHeight: 70)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        }
    }

    private func usesSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Uses")) {
            DigFlowLayout {
                ForEach(DigUse.allCases, id: \.self) { use in
                    DigChip(title: use.displayName, isSelected: find.uses.contains(use)) {
                        self.store.update(self.findID) { find in
                            if find.uses.contains(use) {
                                find.uses.remove(use)
                            } else {
                                find.uses.insert(use)
                            }
                        }
                    }
                }
            }
        }
    }

    private func tagsSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Tags and rating")) {
            TextField(
                String(localized: "Tags, separated by commas"),
                text: Binding(
                    get: { self.store.find(id: self.findID)?.tags.joined(separator: ", ") ?? "" },
                    set: { value in
                        let tags = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        self.store.update(self.findID) { $0.tags = tags }
                    }
                )
            )
            HStack(spacing: 2) {
                ForEach(1 ... 5, id: \.self) { value in
                    Button {
                        self.store.update(self.findID) { $0.rating = $0.rating == value ? nil : value }
                    } label: {
                        Image(systemName: (find.rating ?? 0) >= value ? "star.fill" : "star")
                            .foregroundStyle((find.rating ?? 0) >= value ? Color.yellow : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "\(value) stars"))
                }
                Spacer()
                TextField(String(localized: "BPM"), value: self.binding(\.bpm, default: nil), format: .number)
                    .frame(width: 60)
                TextField(String(localized: "Key"), text: self.optionalText(\.musicalKey))
                    .frame(width: 60)
            }
        }
    }

    private func revisitSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Revisit")) {
            DigRevisitControls(findID: self.findID)
        }
    }

    private func heardSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Where heard")) {
            ForEach(find.sightings.reversed()) { sighting in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: sighting.source.systemImage)
                            .foregroundStyle(.secondary)
                        Text(DigFormatting.heardLine(sighting))
                            .lineLimit(2)
                        Spacer()
                        if let position = sighting.positionSeconds {
                            Button(DigFormatting.timestamp(position)) {
                                var copy = find
                                copy.sightings = [sighting]
                                DiggingPlayback.play(copy, store: self.store, playerService: self.playerService, youtubePlayer: self.youtubePlayer)
                            }
                            .buttonStyle(.borderless)
                            .monospacedDigit()
                        }
                        if let url = self.openURL(for: sighting) {
                            Link(destination: url) {
                                Image(systemName: "arrow.up.right.square")
                            }
                            .help(String(localized: "Open the page"))
                        }
                    }
                    if let line = sighting.tracklistLine {
                        Text(line)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(sighting.at, format: .dateTime.day().month().year().hour().minute())
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .font(.callout)
            }
        }
    }

    private func purchaseSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Purchase")) {
            DigFlowLayout {
                ForEach(DigFormat.allCases, id: \.self) { format in
                    DigChip(title: format.displayName, isSelected: find.purchase.formats.contains(format)) {
                        self.store.update(self.findID) { find in
                            if find.purchase.formats.contains(format) {
                                find.purchase.formats.remove(format)
                            } else {
                                find.purchase.formats.insert(format)
                            }
                        }
                    }
                }
            }
            HStack {
                TextField(String(localized: "Max price"), text: self.$priceText)
                    .onSubmit { self.commitPrice() }
                    .frame(maxWidth: 110)
                Picker(String(localized: "Currency"), selection: Binding(
                    get: { self.store.find(id: self.findID)?.purchase.maxPrice?.currency ?? self.defaultCurrency },
                    set: { currency in
                        self.store.update(self.findID) { find in
                            if let amount = find.purchase.maxPrice?.amount {
                                find.purchase.maxPrice = DigMoney(amount: amount, currency: currency)
                            }
                        }
                    }
                )) {
                    ForEach(VinylSettings.currencies, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(maxWidth: 80)
            }
            .onChange(of: self.priceText) { _, _ in self.commitPrice() }
            Picker(String(localized: "Minimum condition"), selection: self.binding(\.purchase.minCondition, default: nil)) {
                Text(String(localized: "Any")).tag(DigCondition?.none)
                ForEach(DigCondition.allCases, id: \.self) { condition in
                    Text(condition.rawValue).tag(DigCondition?.some(condition))
                }
            }
            TextField(
                String(localized: "Preferred stores, separated by commas"),
                text: Binding(
                    get: { self.store.find(id: self.findID)?.purchase.preferredStores.joined(separator: ", ") ?? "" },
                    set: { value in
                        let stores = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        self.store.update(self.findID) { $0.purchase.preferredStores = stores }
                    }
                )
            )
            TextField(String(localized: "Purchase note"), text: self.binding(\.purchase.note, default: ""), axis: .vertical)
            ForEach(find.purchase.savedOffers) { offer in
                HStack {
                    Text(verbatim: "\(offer.store): \(offer.priceText)")
                    Spacer()
                    Text(String(localized: "checked \(offer.checkedAt.formatted(date: .abbreviated, time: .omitted))"))
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
    }

    private func linksSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Links")) {
            Button(String(localized: "Play from where I heard it")) {
                DiggingPlayback.play(find, store: self.store, playerService: self.playerService, youtubePlayer: self.youtubePlayer)
            }
            .disabled(DiggingPlayback.target(for: find) == nil)
            if let url = find.subject.ids.bandcampAlbumURL ?? find.subject.ids.bandcampTrackURL {
                Link(String(localized: "Open on Bandcamp"), destination: url)
            }
            if let id = find.subject.ids.youtubeVideoId ?? find.sightings.compactMap(\.container?.videoId).first,
               let url = DigCaptureCandidateFactory.youtubeURL(videoId: id, position: find.firstSighting?.positionSeconds)
            {
                Link(String(localized: "Open in YouTube"), destination: url)
            }
            if let id = find.subject.ids.discogsReleaseId, let url = URL(string: "https://www.discogs.com/release/\(id)") {
                Link(String(localized: "Discogs release page"), destination: url)
            }
            if let pin = find.pinnedRelease {
                PinnedReleaseBadge(pin: pin)
            }
            if find.subject.supportsVersionCheck {
                Button(String(localized: "Which record?")) {
                    VersionCheckPresenter.shared.present(VersionCheckRequest(find: find))
                }
                if self.wantlistEnabled {
                    Button(String(localized: "Add to Discogs wantlist")) {
                        DiscogsWantlistController.shared.want(find: find)
                    }
                }
            }
            Button(String(localized: "Where to buy")) {
                VinylFinderPresenter.shared.present(VinylQuery(
                    artist: find.subject.artist ?? "",
                    title: find.subject.release ?? find.subject.title,
                    sourceURL: find.subject.ids.bandcampAlbumURL,
                    trackTitle: find.subject.supportsVersionCheck ? find.subject.displayTitle : nil,
                    findID: find.id
                ))
            }
        }
        .buttonStyle(.link)
    }

    private func diggerSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Suggested by DIGGER")) {
            if let reason = find.origin.reason {
                Text(reason)
                    .font(.callout)
            }
            if let source = find.origin.source {
                Text(source)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(find.diggerNotes) { note in
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.text)
                        .font(.callout)
                    Text(verbatim: "\(note.source) · \(note.at.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func cratesSection(_ find: DigFind) -> some View {
        self.section(String(localized: "Crates")) {
            DigCrateMembershipList(findID: self.findID)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
    }

    private func openURL(for sighting: DigSighting) -> URL? {
        if let videoId = sighting.container?.videoId, sighting.source == .youtube {
            return DigCaptureCandidateFactory.youtubeURL(videoId: videoId, position: sighting.positionSeconds)
        }
        return sighting.pageURL
    }

    private func commitPrice() {
        let normalized = self.priceText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let currency = self.store.find(id: self.findID)?.purchase.maxPrice?.currency ?? self.defaultCurrency
        if normalized.isEmpty {
            self.store.update(self.findID) { $0.purchase.maxPrice = nil }
        } else if let amount = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) {
            self.store.update(self.findID) { $0.purchase.maxPrice = DigMoney(amount: amount, currency: currency) }
        }
    }

    private func delete(_ find: DigFind) {
        let confirmed = DiggingFileTransfer.confirmDelete(
            title: String(localized: "Delete “\(find.subject.title)”?"),
            message: String(localized: "Its notes, sightings and crate places are removed too. This can't be undone.")
        )
        if confirmed {
            self.store.deleteFinds([find.id])
        }
    }
}

struct DigRevisitControls: View {
    let findID: UUID

    @State private var store = DiggingMemoryStore.shared
    @AppStorage(DiggingMemorySettings.revisitDaysKey) private var defaultDays = DiggingMemorySettings.defaultRevisitDays

    var body: some View {
        let find = self.store.find(id: self.findID)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                DigChip(title: String(localized: "Tomorrow"), isSelected: false) { self.set(days: 1) }
                DigChip(title: String(localized: "Next week"), isSelected: false) { self.set(days: 7) }
                DigChip(title: String(localized: "In \(self.defaultDays) days"), isSelected: false) { self.set(days: self.defaultDays) }
                if let gig = self.nextGigDate() {
                    DigChip(title: String(localized: "Before the gig"), isSelected: false) {
                        self.store.update(self.findID) { $0.revisitAfter = Calendar.current.date(byAdding: .day, value: -3, to: gig) ?? gig }
                    }
                }
            }
            if let date = find?.revisitAfter {
                HStack {
                    DatePicker(
                        String(localized: "Revisit after"),
                        selection: Binding(
                            get: { date },
                            set: { value in self.store.update(self.findID) { $0.revisitAfter = value } }
                        ),
                        displayedComponents: .date
                    )
                    Button(String(localized: "Clear")) {
                        self.store.update(self.findID) { $0.revisitAfter = nil }
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func set(days: Int) {
        let date = Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: .now)) ?? .now
        self.store.update(self.findID) { $0.revisitAfter = date }
    }

    private func nextGigDate() -> Date? {
        self.store.crates(containing: self.findID)
            .compactMap(\.gigDate)
            .filter { $0 > .now }
            .min()
    }
}

struct DigCrateMembershipList: View {
    let findID: UUID

    @State private var store = DiggingMemoryStore.shared
    @State private var newCrateName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(self.store.crates.filter { !$0.isArchived }) { crate in
                Toggle(crate.name, isOn: Binding(
                    get: { crate.entries.contains { $0.findID == self.findID } },
                    set: { isOn in
                        if isOn {
                            self.store.add(findIDs: [self.findID], toCrate: crate.id)
                        } else if let entry = crate.entries.first(where: { $0.findID == self.findID }) {
                            DiggingCaptureController.shared.removeFromCrate(entryID: entry.id, crateID: crate.id)
                        }
                    }
                ))
            }
            HStack {
                TextField(String(localized: "New crate"), text: self.$newCrateName)
                    .onSubmit { self.createCrate() }
                Button(String(localized: "Add")) { self.createCrate() }
                    .disabled(self.newCrateName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func createCrate() {
        let name = self.newCrateName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let id = self.store.createCrate(name: name) else { return }
        self.store.add(findIDs: [self.findID], toCrate: id)
        self.newCrateName = ""
    }
}
