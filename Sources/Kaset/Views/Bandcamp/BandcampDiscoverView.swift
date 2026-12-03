import SwiftUI

struct BandcampDiscoverView: View {
    @State private var tag = ""
    @State private var activeTag: BandcampTag?
    @State private var format: BandcampFormat
    @State private var slice: BandcampDiscoverSlice = .new
    @State private var items: [BandcampItem] = []
    @State private var cursor: String?
    @State private var isLoading = false
    @State private var errorMessage: String?

    private static let quickTags = [
        "minimal", "house", "deep house", "techno", "dub techno", "electronic", "breaks", "ambient", "disco", "electro",
    ]
    private static let columns = BandcampLayout.gridColumns

    let initialTag: BandcampTag?

    init(initialFormat: BandcampFormat, initialTag: BandcampTag? = nil) {
        self._format = State(initialValue: initialFormat)
        self._tag = State(initialValue: initialTag?.name ?? "")
        self._activeTag = State(initialValue: initialTag)
        self.initialTag = initialTag
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                self.controls
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 22) {
                    ForEach(self.items) { item in
                        NavigationLink(value: item.route) {
                            BandcampItemCard(item: item)
                        }
                        .buttonStyle(.plain)
                        .task {
                            await self.loadMoreIfNeeded(after: item)
                        }
                    }
                }
                if self.isLoading, self.items.isEmpty {
                    BandcampGridSkeleton()
                } else if self.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if self.cursor != nil, !self.items.isEmpty {
                    Button(String(localized: "Load more")) {
                        Task {
                            await self.load(reset: false)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(24)
        }
        .navigationTitle(self.title)
        .task(id: self.queryKey) {
            await self.load(reset: true)
        }
    }

    private var title: String {
        if self.initialTag != nil {
            return self.activeTag?.name ?? String(localized: "Discover")
        }
        return self.format == .vinyl ? String(localized: "Vinyl") : String(localized: "Discover")
    }

    private var queryKey: String {
        "\(self.activeTag?.slug ?? "")|\(self.format.rawValue)|\(self.slice.rawValue)"
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField(String(localized: "Tag (e.g. minimal, dub techno)"), text: self.$tag)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 280)
                    .onSubmit {
                        let slug = BandcampParser.normalizedTag(self.tag)
                        self.activeTag = slug.isEmpty ? nil : BandcampTag(name: self.tag, slug: slug)
                    }
                Picker(String(localized: "Format"), selection: self.$format) {
                    ForEach(BandcampFormat.allCases) { format in
                        Text(format.label).tag(format)
                    }
                }
                .fixedSize()
                Picker(String(localized: "Sort"), selection: self.$slice) {
                    ForEach(BandcampDiscoverSlice.allCases) { slice in
                        Text(slice.label).tag(slice)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.quickTags, id: \.self) { tag in
                        let quickTag = BandcampTag(name: tag, slug: BandcampParser.normalizedTag(tag))
                        let isActive = self.activeTag?.slug == quickTag.slug
                        Button(tag) {
                            self.tag = isActive ? "" : tag
                            self.activeTag = isActive ? nil : quickTag
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isActive ? BandcampStyle.accent : Color.secondary.opacity(0.12), in: .capsule)
                        .foregroundStyle(isActive ? .white : .primary)
                    }
                }
            }
        }
    }

    private func loadMoreIfNeeded(after item: BandcampItem) async {
        guard item.id == self.items.last?.id, self.cursor != nil, !self.isLoading else { return }
        await self.load(reset: false)
    }

    private func load(reset: Bool) async {
        if reset {
            self.items = []
            self.cursor = nil
        }
        self.isLoading = true
        self.errorMessage = nil
        defer { self.isLoading = false }
        do {
            let page = try await BandcampClient.shared.discover(
                tag: self.activeTag?.slug,
                format: self.format,
                slice: self.slice,
                cursor: reset ? nil : self.cursor
            )
            let known = Set(self.items.map(\.id))
            self.items += page.items.filter { !known.contains($0.id) }
            self.cursor = page.items.isEmpty ? nil : page.cursor
        } catch is CancellationError {
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }
}
