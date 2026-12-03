import SwiftUI

struct PinnedReleaseBadge: View {
    let pin: DigPinnedRelease
    var compact = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "pin.fill")
                .font(.system(size: self.compact ? 9 : 10, weight: .semibold))
            Text(verbatim: self.compact ? self.pin.shortLine : "\(self.pin.shortLine) · \(self.pin.confidence.displayName)")
                .lineLimit(1)
        }
        .font(.system(size: self.compact ? 10 : 11, weight: .medium))
        .foregroundStyle(self.pin.confidence == .chosenByUser ? Color.orange : Color.secondary)
        .padding(.horizontal, self.compact ? 0 : 7)
        .padding(.vertical, self.compact ? 0 : 3)
        .background {
            if !self.compact {
                Capsule().fill(.quaternary.opacity(0.45))
            }
        }
        .help(self.pin.displayLine)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Pinned record: \(self.pin.displayLine)"))
    }
}
