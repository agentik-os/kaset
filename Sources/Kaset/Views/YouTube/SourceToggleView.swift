import SwiftUI

struct SourceToggleView: View {
    private static let brandAccent = PackageResourceLookup.brandAccent

    @Environment(\.usesLegacyMacOS15UI) private var usesLegacyMacOS15UI
    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @State private var settings = SettingsManager.shared

    @Namespace private var segmentNamespace

    var body: some View {
        Group {
            if !self.usesLegacyMacOS15UI, #available(macOS 26.0, *) {
                self.segments
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                self.segments
                    .background(.quaternary.opacity(0.5), in: Capsule())
            }
        }
        .accessibilityIdentifier(AccessibilityID.SourceToggle.container)
        .accessibilityElement(children: .contain)
    }

    private var segments: some View {
        HStack(spacing: 2) {
            ForEach(AppSource.allCases) { source in
                self.segment(for: source)
            }
        }
        .padding(3)
    }

    private func segment(for source: AppSource) -> some View {
        let isSelected = self.settings.appSource == source

        return Button {
            self.select(source)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: source.icon)
                    .font(.system(size: self.settings.sourceToggleIconsOnly ? 13 : 10, weight: .semibold))
                if !self.settings.sourceToggleIconsOnly {
                    Text(source.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        .background {
            if isSelected {
                Capsule()
                    .fill(source == .bandcamp ? BandcampStyle.accent : Self.brandAccent)
                    .matchedGeometryEffect(id: "selectedSegment", in: self.segmentNamespace)
            }
        }
        .accessibilityIdentifier(AccessibilityID.SourceToggle.segment(for: source))
        .accessibilityLabel(source.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .help(self.helpText(for: source))
    }

    private func helpText(for source: AppSource) -> String {
        switch source {
        case .music: String(localized: "Switch to YouTube Music")
        case .video: String(localized: "Switch to YouTube")
        case .bandcamp: String(localized: "Switch to Bandcamp")
        }
    }

    private func select(_ source: AppSource) {
        guard self.settings.appExperience.showsSourceToggle,
              self.settings.appSource != source
        else { return }

        if source == .music {
            self.youtubePlayer.prepareForSourceSwitch()
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            self.settings.appSource = source
        }
        HapticService.navigation()
        DiagnosticsLogger.ui.info("Source toggled to \(source.rawValue)")
    }
}

extension AccessibilityID {
    enum SourceToggle {
        static let container = "sidebar.sourceToggle"

        static func segment(for source: AppSource) -> String {
            "sidebar.sourceToggle.\(source.rawValue)"
        }
    }
}

#Preview {
    SourceToggleView()
        .frame(width: 220)
        .padding()
}
