import SwiftUI

struct DigChip: View {
    let title: String
    var systemImage: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(self.title)
                    .font(.system(size: 12, weight: self.isSelected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(self.isSelected ? Color.white : Color.primary)
            .background {
                if self.isSelected {
                    Capsule().fill(PackageResourceLookup.brandAccent)
                }
            }
            .compatGlass(interactive: true, in: .capsule, isEnabled: !self.isSelected)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(self.isSelected ? .isSelected : [])
    }
}

struct DigFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let rows = self.rows(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + CGFloat(max(rows.count - 1, 0)) * self.spacing
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var y = bounds.minY
        for row in self.rows(maxWidth: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + self.spacing
            }
            y += row.height + self.spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + self.spacing + size.width
            if needed > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + self.spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

struct DigFindArtwork: View {
    let find: DigFind
    var size: CGFloat = 40

    var body: some View {
        BandcampArtwork(
            url: self.find.subject.artworkURL,
            cornerRadius: self.find.subject.kind == .artist ? 999 : 6,
            targetSize: CGSize(width: self.size * 2, height: self.size * 2)
        )
        .frame(width: self.size, height: self.size)
    }
}

struct DigStatusBadges: View {
    let find: DigFind

    var body: some View {
        HStack(spacing: 6) {
            if self.find.liked {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.pink)
                    .help(String(localized: "I like it"))
            }
            switch self.find.acquisition {
            case .wanted:
                Image(systemName: "cart.fill")
                    .foregroundStyle(PackageResourceLookup.brandAccent)
                    .help(String(localized: "Wanted"))
            case .owned:
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .help(String(localized: "Owned"))
            case .none:
                EmptyView()
            }
            if self.find.verdict == .kept {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
                    .help(String(localized: "Kept"))
            } else if self.find.verdict == .passed {
                Image(systemName: "xmark.circle")
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Passed"))
            }
            if self.find.isSuggestedByDigger {
                Text(verbatim: "DIGGER")
                    .font(.system(size: 9, weight: .heavy))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .capsule)
                    .help(String(localized: "Suggested by DIGGER"))
            }
        }
        .font(.system(size: 11))
    }
}

enum DigFormatting {
    static func timestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func heardLine(_ sighting: DigSighting) -> String {
        var parts = [sighting.source.displayName]
        if let container = sighting.container?.title, !container.isEmpty {
            parts.append(container)
        } else if let context = sighting.pageContext, !context.isEmpty {
            parts.append(context)
        }
        return parts.joined(separator: " · ")
    }
}
