import SwiftUI

struct DigQuickEditSheet: View {
    let findID: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var store = DiggingMemoryStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let find = self.store.find(id: self.findID) {
                HStack(spacing: 12) {
                    DigFindArtwork(find: find, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(find.subject.title)
                            .font(.headline)
                            .lineLimit(2)
                        if let artist = find.subject.artist {
                            Text(artist)
                                .foregroundStyle(.secondary)
                        }
                        if let sighting = find.lastSighting {
                            Text(DigFormatting.heardLine(sighting))
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }

                TextField(String(localized: "Version (e.g. Original Mix, Dub)"), text: Binding(
                    get: { self.store.find(id: self.findID)?.subject.version ?? "" },
                    set: { value in
                        let trimmed = value.trimmingCharacters(in: .whitespaces)
                        self.store.update(self.findID) { $0.subject.version = trimmed.isEmpty ? nil : value }
                    }
                ))

                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Why I like it"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextEditor(text: Binding(
                        get: { self.store.find(id: self.findID)?.why ?? "" },
                        set: { value in self.store.update(self.findID) { $0.why = value } }
                    ))
                    .font(.callout)
                    .frame(height: 64)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                }

                HStack(spacing: 8) {
                    DigChip(title: String(localized: "I like it"), systemImage: find.liked ? "heart.fill" : "heart", isSelected: find.liked) {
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

                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Revisit"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    DigRevisitControls(findID: self.findID)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Crates"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    DigCrateMembershipList(findID: self.findID)
                }
            } else {
                ContentUnavailableView(String(localized: "This find was removed"), systemImage: "tray")
            }

            HStack {
                Text(String(localized: "Changes are saved as you type."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "Done")) {
                    self.dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onExitCommand {
            self.dismiss()
        }
    }
}
