import SwiftUI

struct DiggingCratesView: View {
    let host: DiggingHost

    @State private var store = DiggingMemoryStore.shared
    @State private var openCrateID: UUID?
    @State private var showsArchived = false

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 18)]

    var body: some View {
        Group {
            if let id = self.openCrateID, self.store.crate(id: id) != nil {
                DigCrateDetailView(crateID: id) {
                    self.openCrateID = nil
                }
            } else {
                self.grid
            }
        }
        .navigationTitle(String(localized: "Crates"))
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "Crates"))
                            .font(.system(size: 28, weight: .bold))
                        Text(String(localized: "Selections with a purpose: a gig, a set, a shopping trip."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        if let id = self.store.createCrate(name: String(localized: "New crate")) {
                            self.openCrateID = id
                        }
                    } label: {
                        Label(String(localized: "New crate"), systemImage: "plus")
                    }
                    .compatGlassProminentButton()
                    .disabled(self.store.isReadOnly)
                }

                let active = self.store.crates.filter { !$0.isArchived }.sorted { $0.updatedAt > $1.updatedAt }
                if active.isEmpty {
                    ContentUnavailableView {
                        Label(String(localized: "No crates yet"), systemImage: "square.stack.3d.up")
                    } description: {
                        Text(String(localized: "Create a crate, then add finds from the Finds list or any card's menu."))
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    LazyVGrid(columns: self.columns, alignment: .leading, spacing: 18) {
                        ForEach(active) { crate in
                            self.card(crate)
                        }
                    }
                    .accessibilityIdentifier(AccessibilityID.Digging.cratesGrid)
                }

                let archived = self.store.crates.filter(\.isArchived)
                if !archived.isEmpty {
                    DisclosureGroup(isExpanded: self.$showsArchived) {
                        LazyVGrid(columns: self.columns, alignment: .leading, spacing: 18) {
                            ForEach(archived) { crate in
                                self.card(crate)
                                    .opacity(0.7)
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        Text(String(localized: "Archived (\(archived.count))"))
                            .font(.headline)
                    }
                }
            }
            .padding(24)
        }
    }

    private func card(_ crate: DigCrate) -> some View {
        Button {
            self.openCrateID = crate.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                self.mosaic(crate)
                Text(crate.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let gig = crate.gigDate {
                        Label(gig.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                    }
                    Text(String(localized: "\(crate.acceptedEntries.count) finds"))
                    if !crate.pendingSuggestions.isEmpty {
                        Text(String(localized: "\(crate.pendingSuggestions.count) suggested"))
                            .foregroundStyle(PackageResourceLookup.brandAccent)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !crate.purpose.isEmpty {
                    Text(crate.purpose)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
                if crate.budget != nil {
                    DigBudgetMeter(summary: DiggingMemoryStore.budget(for: crate, finds: self.store.finds))
                }
            }
            .padding(12)
            .compatGlass(interactive: true, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private func mosaic(_ crate: DigCrate) -> some View {
        let finds = crate.acceptedEntries.prefix(4).compactMap { self.store.find(id: $0.findID) }
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if finds.isEmpty {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: "square.stack.3d.up")
                                .font(.largeTitle)
                                .foregroundStyle(.tertiary)
                        }
                } else {
                    Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                        GridRow {
                            self.tile(finds, 0)
                            self.tile(finds, 1)
                        }
                        GridRow {
                            self.tile(finds, 2)
                            self.tile(finds, 3)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                }
            }
    }

    @ViewBuilder
    private func tile(_ finds: [DigFind], _ index: Int) -> some View {
        if finds.indices.contains(index) {
            BandcampArtwork(url: finds[index].subject.artworkURL, cornerRadius: 0, targetSize: CGSize(width: 240, height: 240))
        } else {
            Rectangle().fill(.quaternary)
        }
    }
}

struct DigBudgetMeter: View {
    let summary: DigBudgetSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let budget = self.summary.budget, let planned = self.plannedInBudgetCurrency {
                let fraction = budget.amount > 0 ? min(NSDecimalNumber(decimal: planned / budget.amount).doubleValue, 1) : 1
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule()
                            .fill(self.summary.isOver ? Color.red : PackageResourceLookup.brandAccent)
                            .frame(width: proxy.size.width * fraction)
                    }
                }
                .frame(height: 6)
            }
            Text(DigBudgetText.line(self.summary))
                .font(.caption)
                .foregroundStyle(self.summary.isOver ? .red : .secondary)
        }
    }

    private var plannedInBudgetCurrency: Decimal? {
        guard let budget = self.summary.budget else { return nil }
        if self.summary.totals.isEmpty {
            return 0
        }
        guard self.summary.totals.count == 1, let total = self.summary.totals.first, total.currency == budget.currency else { return nil }
        return total.amount
    }
}

enum DigBudgetText {
    static func line(_ summary: DigBudgetSummary) -> String {
        let planned = summary.totals.map { DigMoney(amount: $0.amount, currency: $0.currency).formatted }
        let plannedText = planned.isEmpty ? DigMoney(amount: 0, currency: summary.budget?.currency ?? "EUR").formatted : planned.joined(separator: " + ")
        guard let budget = summary.budget else {
            return String(localized: "Planned \(plannedText)")
        }
        guard let remaining = summary.remaining else {
            return String(localized: "Planned \(plannedText) of \(budget.formatted)")
        }
        if remaining.amount < 0 {
            let over = DigMoney(amount: -remaining.amount, currency: remaining.currency).formatted
            return String(localized: "Planned \(plannedText) of \(budget.formatted), over budget by \(over)")
        }
        return String(localized: "Planned \(plannedText) of \(budget.formatted), \(remaining.formatted) left")
    }
}
