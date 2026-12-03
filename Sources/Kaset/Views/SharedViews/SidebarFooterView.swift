import SwiftUI

struct SidebarFooterView: View {
    enum Account {
        case google
        case bandcamp
    }

    var account: Account = .google
    @State private var settings = SettingsManager.shared

    var body: some View {
        VStack(spacing: 0) {
            Divider()
                .opacity(0.3)

            switch self.account {
            case .google:
                SidebarProfileView()
            case .bandcamp:
                BandcampSidebarProfileView()
            }

            if self.settings.appExperience.showsSourceToggle {
                SourceToggleView()
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
    }
}

#Preview {
    SidebarFooterView()
        .frame(width: 220)
}
