import SwiftUI

struct DiscogsAttribution: View {
    var body: some View {
        Link(destination: URL(string: "https://www.discogs.com") ?? URL(fileURLWithPath: "/")) {
            Text(String(localized: "Data provided by Discogs"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .help("discogs.com")
    }
}
