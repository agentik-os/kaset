import SwiftUI

struct DigCrateDetailView: View {
    let crateID: UUID
    let onBack: () -> Void

    @Environment(PlayerService.self) private var playerService
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    @State private var store = DiggingMemoryStore.shared
    @State private var budgetText = ""
    @AppStorage(VinylSettings.currencyKey) private var defaultCurrency = VinylSettings.defaultCurrency

    var body: some View {
        if let crate = self.store.crate(id: self.crateID) {
            List {
                Section {
                    self.header(crate)
                }
                Section(String(localized: "Finds")) {
                    if crate.acceptedEntries.isEmpty {
                        Text(String(localized: "Add finds from the Finds list, the inspector or any card's menu."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(crate.acceptedEntries) { entry in
                        self.entryRow(entry, in: crate)
                    }
                    .onMove { source, destination in
                        self.store.moveEntries(in: self.crateID, from: source, to: destination)
                    }
                }
                if !crate.pendingSuggestions.isEmpty {
                    Section(String(localized: "Suggested by DIGGER")) {
                        ForEach(crate.pendingSuggestions) { entry in
                            self.suggestionRow(entry)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .task(id: self.crateID) {
                self.budgetText = crate.budget.map { DigCSVExporter.decimalString($0.amount) } ?? ""
            }
        }
    }

    private func header(_ crate: DigCrate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    self.onBack()
                } label: {
                    Label(String(localized: "Crates"), systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)
                Spacer()
                self.actionsMenu(crate)
            }
            TextField(String(localized: "Crate name"), text: self.crateBinding(\.name, default: ""))
                .font(.system(size: 24, weight: .bold))
                .textFieldStyle(.plain)
            TextField(String(localized: "Purpose (e.g. warm-up at the club, Sunday digging trip)"), text: self.crateBinding(\.purpose, default: ""), axis: .vertical)
                .textFieldStyle(.plain)
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Toggle(String(localized: "Gig date"), isOn: Binding(
                    get: { self.store.crate(id: self.crateID)?.gigDate != nil },
                    set: { isOn in
                        self.store.updateCrate(self.crateID) { $0.gigDate = isOn ? Calendar.current.date(byAdding: .day, value: 7, to: .now) : nil }
                    }
                ))
                if let gig = crate.gigDate {
                    DatePicker(
                        String(localized: "Gig date"),
                        selection: Binding(get: { gig }, set: { value in self.store.updateCrate(self.crateID) { $0.gigDate = value } }),
                        displayedComponents: .date
                    )
                    .labelsHidden()
                }
                Spacer()
                Text(String(localized: "Budget"))
                TextField(String(localized: "Amount"), text: self.$budgetText)
                    .frame(width: 80)
                    .onChange(of: self.budgetText) { _, _ in self.commitBudget() }
                Picker(String(localized: "Currency"), selection: Binding(
                    get: { self.store.crate(id: self.crateID)?.budget?.currency ?? self.defaultCurrency },
                    set: { currency in
                        self.store.updateCrate(self.crateID) { crate in
                            if let amount = crate.budget?.amount {
                                crate.budget = DigMoney(amount: amount, currency: currency)
                            }
                        }
                    }
                )) {
                    ForEach(VinylSettings.currencies, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 80)
            }
            DigBudgetMeter(summary: DiggingMemoryStore.budget(for: crate, finds: self.store.finds))
        }
        .padding(.vertical, 8)
    }

    private func actionsMenu(_ crate: DigCrate) -> some View {
        Menu {
            Button(String(localized: "Export crate as JSON…")) {
                DiggingFileTransfer.export(scope: .crate(crate.id), format: .json, suggestedName: DiggingFileTransfer.exportFileName(crate.name))
            }
            Button(String(localized: "Export crate as CSV…")) {
                DiggingFileTransfer.export(scope: .crate(crate.id), format: .csv, suggestedName: DiggingFileTransfer.exportFileName(crate.name))
            }
            Button(String(localized: "Copy as text")) {
                DiggingFileTransfer.copy(self.store.copyText(forCrate: crate.id))
            }
            Divider()
            Button(crate.isArchived ? String(localized: "Unarchive") : String(localized: "Archive")) {
                self.store.updateCrate(crate.id) { $0.isArchived.toggle() }
            }
            Button(String(localized: "Delete crate…"), role: .destructive) {
                let confirmed = DiggingFileTransfer.confirmDelete(
                    title: String(localized: "Delete the crate “\(crate.name)”?"),
                    message: String(localized: "The finds stay in your memory.")
                )
                guard confirmed else { return }
                self.store.deleteCrate(crate.id)
                self.onBack()
            }
        } label: {
            Label(String(localized: "Crate actions"), systemImage: "ellipsis.circle")
        }
        .menuStyle(.button)
        .labelStyle(.iconOnly)
        .fixedSize()
    }

    private func entryRow(_ entry: DigCrateEntry, in crate: DigCrate) -> some View {
        HStack(spacing: 10) {
            if let find = self.store.find(id: entry.findID) {
                DigFindArtwork(find: find, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(find.subject.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(find.subject.artist ?? "")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                DigStatusBadges(find: find)
                Menu {
                    Button(String(localized: "No role")) { self.setRole(nil, entry: entry) }
                    ForEach(DigUse.allCases, id: \.self) { use in
                        Button(use.displayName) { self.setRole(use, entry: entry) }
                    }
                } label: {
                    Text(entry.role?.displayName ?? String(localized: "Role"))
                }
                .fixedSize()
                .controlSize(.small)
                TextField(
                    find.purchase.maxPrice.map(\.formatted) ?? String(localized: "Planned"),
                    text: Binding(
                        get: { entry.plannedPrice.map { DigCSVExporter.decimalString($0.amount) } ?? "" },
                        set: { value in self.setPlannedPrice(value, entry: entry, crate: crate) }
                    )
                )
                .frame(width: 70)
                .controlSize(.small)
                Button {
                    DiggingPlayback.play(find, store: self.store, playerService: self.playerService, youtubePlayer: self.youtubePlayer)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Play from where you heard it"))
                .disabled(DiggingPlayback.target(for: find) == nil)
            }
            Button {
                self.removeEntry(entry)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Remove from crate"))
        }
    }

    private func suggestionRow(_ entry: DigCrateEntry) -> some View {
        HStack(spacing: 10) {
            if let find = self.store.find(id: entry.findID) {
                DigFindArtwork(find: find, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(find.subject.displayLine)
                        .lineLimit(1)
                    if let suggestion = entry.suggestion {
                        Text(verbatim: "\(suggestion.reason) · \(suggestion.source)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            Spacer()
            Button(String(localized: "Accept")) {
                self.store.acceptSuggestion(entry.id, in: self.crateID)
            }
            Button(String(localized: "Dismiss")) {
                self.store.dismissSuggestion(entry.id, in: self.crateID)
            }
        }
        .opacity(0.8)
        .controlSize(.small)
    }

    private func crateBinding<T>(_ keyPath: WritableKeyPath<DigCrate, T>, default fallback: T) -> Binding<T> {
        Binding(
            get: { self.store.crate(id: self.crateID)?[keyPath: keyPath] ?? fallback },
            set: { value in self.store.updateCrate(self.crateID) { $0[keyPath: keyPath] = value } }
        )
    }

    private func setRole(_ role: DigUse?, entry: DigCrateEntry) {
        self.store.updateEntry(entry.id, in: self.crateID) { $0.role = role }
    }

    private func setPlannedPrice(_ text: String, entry: DigCrateEntry, crate: DigCrate) {
        let normalized = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let currency = crate.budget?.currency ?? self.defaultCurrency
        if normalized.isEmpty {
            self.store.updateEntry(entry.id, in: self.crateID) { $0.plannedPrice = nil }
        } else if let amount = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) {
            self.store.updateEntry(entry.id, in: self.crateID) { $0.plannedPrice = DigMoney(amount: amount, currency: currency) }
        }
    }

    private func commitBudget() {
        let normalized = self.budgetText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let currency = self.store.crate(id: self.crateID)?.budget?.currency ?? self.defaultCurrency
        if normalized.isEmpty {
            self.store.updateCrate(self.crateID) { $0.budget = nil }
        } else if let amount = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) {
            self.store.updateCrate(self.crateID) { $0.budget = DigMoney(amount: amount, currency: currency) }
        }
    }

    private func removeEntry(_ entry: DigCrateEntry) {
        guard let removed = self.store.removeEntry(entry.id, from: self.crateID) else { return }
        let crateID = self.crateID
        let store = self.store
        UndoToastCenter.shared.show(String(localized: "Removed from crate"), systemImage: "minus.circle", undo: {
            store.reinsertEntry(removed.entry, at: removed.index, in: crateID)
        })
    }
}
