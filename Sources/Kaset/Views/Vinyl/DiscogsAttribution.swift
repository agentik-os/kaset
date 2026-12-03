import SwiftUI

struct DiscogsAttribution: View {
    var url: URL?

    var body: some View {
        Link(destination: self.url ?? URL(string: "https://www.discogs.com") ?? URL(fileURLWithPath: "/")) {
            Text(String(localized: "Data provided by Discogs"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .help(self.url?.host() ?? "discogs.com")
    }
}
