import SwiftUI

enum BandcampLayout {
    static let gridColumns = [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18, alignment: .top)]
    static let gridSpacing: CGFloat = 22
    static let pagePadding: CGFloat = 24
}

struct BandcampCardSkeleton: View {
    var isRound = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if self.isRound {
                        SkeletonView.circle
                    } else {
                        SkeletonView.rectangle(cornerRadius: 8)
                    }
                }
            VStack(alignment: .leading, spacing: 5) {
                SkeletonView.rectangle(cornerRadius: 3)
                    .frame(height: 13)
                    .padding(.trailing, 30)
                SkeletonView.rectangle(cornerRadius: 3)
                    .frame(width: 90, height: 11)
                SkeletonView.rectangle(cornerRadius: 3)
                    .frame(width: 120, height: 10)
            }
            .padding(.horizontal, 2)
        }
        .accessibilityHidden(true)
    }
}

struct BandcampGridSkeleton: View {
    var count = 12
    var isRound = false

    var body: some View {
        LazyVGrid(columns: BandcampLayout.gridColumns, alignment: .leading, spacing: BandcampLayout.gridSpacing) {
            ForEach(0 ..< self.count, id: \.self) { _ in
                BandcampCardSkeleton(isRound: self.isRound)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Loading"))
    }
}

struct BandcampRowSkeleton: View {
    var thumbnailSize: CGFloat = 52
    var isRound = false

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if self.isRound {
                    SkeletonView.circle
                } else {
                    SkeletonView.rectangle(cornerRadius: 6)
                }
            }
            .frame(width: self.thumbnailSize, height: self.thumbnailSize)
            VStack(alignment: .leading, spacing: 6) {
                SkeletonView.rectangle(cornerRadius: 3)
                    .frame(width: 220, height: 13)
                SkeletonView.rectangle(cornerRadius: 3)
                    .frame(width: 150, height: 11)
            }
            Spacer()
        }
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }
}

struct BandcampAlbumSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .bottom, spacing: 22) {
                    SkeletonView.rectangle(cornerRadius: 8)
                        .frame(width: 230, height: 230)
                    VStack(alignment: .leading, spacing: 10) {
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 320, height: 30)
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 160, height: 18)
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 240, height: 13)
                        HStack(spacing: 10) {
                            SkeletonView.capsule
                                .frame(width: 96, height: 32)
                            SkeletonView.capsule
                                .frame(width: 150, height: 32)
                        }
                        .padding(.top, 6)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(0 ..< 8, id: \.self) { _ in
                        HStack(spacing: 12) {
                            SkeletonView.rectangle(cornerRadius: 3)
                                .frame(width: 18, height: 12)
                            SkeletonView.rectangle(cornerRadius: 3)
                                .frame(width: 260, height: 13)
                            Spacer()
                            SkeletonView.rectangle(cornerRadius: 3)
                                .frame(width: 36, height: 12)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 6)
                        Divider()
                    }
                }
                .frame(maxWidth: 760)
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDisabled(true)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Loading"))
    }
}

struct BandcampProfileSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 18) {
                    SkeletonView.circle
                        .frame(width: 110, height: 110)
                    VStack(alignment: .leading, spacing: 10) {
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 260, height: 30)
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 140, height: 13)
                        SkeletonView.rectangle(cornerRadius: 4)
                            .frame(width: 100, height: 13)
                    }
                }
                SkeletonView.capsule
                    .frame(width: 120, height: 32)
                BandcampGridSkeleton(count: 8)
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDisabled(true)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Loading"))
    }
}
