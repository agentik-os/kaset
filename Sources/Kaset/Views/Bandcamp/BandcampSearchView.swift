import SwiftUI

struct BandcampSearchView: View {
    @State private var query = ""
    @State private var results: [BandcampItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var fansOnly = false

    var body: some View {
        List {
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            ForEach(self.results) { item in
                NavigationLink(value: item.route) {
                    HStack(spacing: 12) {
                        BandcampArtwork(url: item.artURL, cornerRadius: item.kind.isRelease ? 4 : 999)
                            .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Text([Self.kindLabel(item.kind), item.artist, item.subtitle].compactMap(\.self).joined(separator: " · "))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .overlay {
            if self.isLoading {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(0 ..< 8, id: \.self) { index in
                        BandcampRowSkeleton(isRound: index % 4 == 3)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .windowBackgroundColor))
            } else if self.results.isEmpty, self.errorMessage == nil {
                ContentUnavailableView(
                    String(localized: "Search Bandcamp"),
                    systemImage: "magnifyingglass",
                    description: Text("Artists, labels, albums and tracks")
                )
            }
        }
        .searchable(text: self.$query, placement: .toolbar, prompt: String(localized: "Search Bandcamp"))
        .searchScopes(self.$fansOnly) {
            Text(String(localized: "Music")).tag(false)
            Text(String(localized: "Fans")).tag(true)
        }
        .onSubmit(of: .search) {
            Task {
                await self.search()
            }
        }
        .onChange(of: self.fansOnly) { _, _ in
            Task {
                await self.search()
            }
        }
        .navigationTitle(String(localized: "Search"))
    }

    private static func kindLabel(_ kind: BandcampItemKind) -> String {
        switch kind {
        case .album: String(localized: "Album")
        case .track: String(localized: "Track")
        case .band: String(localized: "Artist")
        case .label: String(localized: "Label")
        case .fan: String(localized: "Fan")
        }
    }

    private func search() async {
        let text = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        self.isLoading = true
        self.errorMessage = nil
        defer { self.isLoading = false }
        do {
            self.results = try await BandcampClient.shared.search(text, fansOnly: self.fansOnly)
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }
}
