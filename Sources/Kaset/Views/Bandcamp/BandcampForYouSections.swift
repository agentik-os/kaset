import AppKit
import SwiftUI

struct BandcampForYouSectionView: View {
    let section: BandcampForYouSection
    @Bindable var model: BandcampForYouModel
    @Bindable var queueBuilder: BandcampReleaseQueueBuilder

    var body: some View {
        switch self.section.state {
        case .idle, .loading:
            BandcampForYouShelfPlaceholder(title: self.section.title)
                .task(id: "\(self.section.id)-\(self.model.readyGeneration)") {
                    self.model.ensureLazySection(self.section)
                }
        case .empty:
            if self.section.kind == .newForYou, !self.model.chips.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(self.section.title)
                        .font(.title3.weight(.semibold))
                    BandcampForYouChipsRow(model: self.model)
                }
            }
        case .ready:
            if self.section.kind == .morePicks {
                self.grid
            } else {
                self.shelf
            }
        }
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            if self.section.kind == .newForYou, !self.model.chips.isEmpty {
                BandcampForYouChipsRow(model: self.model)
            }
            BandcampShelfRow(title: self.section.title, trailing: self.trailing) {
                ForEach(self.section.picks) { pick in
                    BandcampForYouCard(pick: pick, siblings: self.section.picks, model: self.model)
                        .frame(width: 160)
                }
            }
        }
    }

    private var trailing: AnyView? {
        let hasPreviews = self.section.picks.contains { $0.playablePreview() != nil }
        guard hasPreviews || self.section.seed != nil else { return nil }
        return AnyView(HStack(spacing: 10) {
            if let seed = self.section.seed {
                NavigationLink(value: seed.item.route) {
                    HStack(spacing: 6) {
                        BandcampArtwork(url: seed.item.artURL, cornerRadius: 4, targetSize: CGSize(width: 80, height: 80))
                            .frame(width: 28, height: 28)
                        Text(seed.item.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: 180, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .help(String(localized: "Open release"))
            }
            if hasPreviews {
                Button {
                    self.model.playPreviews(self.section.picks)
                } label: {
                    Label(String(localized: "Play previews"), systemImage: "play.fill")
                }
                .buttonStyle(.bordered)
                .help(String(localized: "Play the featured track of each release, one after another"))
            }
        })
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(self.section.title)
                .font(.title3.weight(.semibold))
            HStack(spacing: 10) {
                BandcampPlayAllBar(releases: self.section.picks.map(\.item), builder: self.queueBuilder)
                if self.section.picks.contains(where: { $0.playablePreview() != nil }) {
                    Button {
                        self.model.playPreviews(self.section.picks)
                    } label: {
                        Label(String(localized: "Play previews"), systemImage: "waveform")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .help(String(localized: "Play the featured track of each release, one after another"))
                }
            }
            LazyVGrid(columns: BandcampLayout.gridColumns, alignment: .leading, spacing: BandcampLayout.gridSpacing) {
                ForEach(self.section.picks) { pick in
                    BandcampForYouCard(pick: pick, siblings: self.section.picks, model: self.model)
                }
            }
        }
    }
}

struct BandcampForYouShelfPlaceholder: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(self.title)
                .font(.title3.weight(.semibold))
            HStack(alignment: .top, spacing: 16) {
                ForEach(0 ..< 6, id: \.self) { _ in
                    BandcampCardSkeleton()
                        .frame(width: 160)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Loading"))
    }
}

struct BandcampForYouChipsRow: View {
    @Bindable var model: BandcampForYouModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(self.model.chips) { tag in
                    let isActive = (self.model.activeChip ?? self.model.chips.first) == tag
                    Button(tag.name) {
                        if NSEvent.modifierFlags.contains(.command) {
                            BandcampNavigator.shared.push(.tag(tag.bandcampTag))
                        } else {
                            self.model.selectChip(tag)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isActive ? BandcampStyle.accent : Color.secondary.opacity(0.12), in: .capsule)
                    .foregroundStyle(isActive ? .white : .primary)
                    .help(String(localized: "⌘-click to open this tag"))
                }
            }
        }
    }
}

struct BandcampForYouHeroSkeleton: View {
    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            SkeletonView.rectangle(cornerRadius: 14)
                .frame(width: 300, height: 300)
            VStack(alignment: .leading, spacing: 12) {
                SkeletonView.rectangle(cornerRadius: 3)
                    .frame(width: 140, height: 11)
                SkeletonView.rectangle(cornerRadius: 4)
                    .frame(width: 360, height: 30)
                SkeletonView.rectangle(cornerRadius: 4)
                    .frame(width: 180, height: 18)
                SkeletonView.rectangle(cornerRadius: 14)
                    .frame(maxWidth: 520)
                    .frame(height: 80)
                HStack(spacing: 10) {
                    SkeletonView.capsule
                        .frame(width: 130, height: 32)
                    SkeletonView.capsule
                        .frame(width: 120, height: 32)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .background(Color.secondary.opacity(0.06), in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Loading"))
    }
}

struct BandcampForYouUndoToast: View {
    let toast: BandcampForYouHiddenToast
    let onUndo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "eye.slash")
                .foregroundStyle(.secondary)
            Text(self.toast.title)
                .font(.callout.weight(.medium))
                .lineLimit(1)
            Button(String(localized: "Hidden. Undo")) {
                self.onUndo()
            }
            .buttonStyle(.borderless)
            .foregroundStyle(BandcampStyle.accent)
            Button {
                self.onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(String(localized: "Close"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .compatGlass(in: .capsule)
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }
}
