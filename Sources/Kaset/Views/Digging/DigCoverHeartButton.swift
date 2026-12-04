import SwiftUI

struct DigCoverHeartButton: View {
    static func isVisible(isHovering: Bool, isFocused: Bool, isLiked: Bool) -> Bool {
        isHovering || isFocused || isLiked
    }

    let isLiked: Bool
    let help: String
    var size: CGFloat = 30
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Image(systemName: self.isLiked ? "heart.fill" : "heart")
                .font(.system(size: self.size * 0.45, weight: .semibold))
                .foregroundStyle(self.isLiked ? Color.red : Color.white)
                .frame(width: self.size, height: self.size)
                .background(.black.opacity(0.55), in: .circle)
                .contentShape(.circle)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(self.help)
        .accessibilityIdentifier(AccessibilityID.Digging.coverLikeButton)
        .accessibilityLabel(self.isLiked ? String(localized: "Unlike") : String(localized: "Like"))
        .accessibilityValue(self.isLiked ? String(localized: "Liked") : String(localized: "Not liked"))
    }
}
