import SwiftUI

struct BandcampInfluenceFilterBar: View {
    @Binding var format: BandcampInfluenceFormatFilter
    @Binding var period: BandcampInfluencePeriod
    @Binding var source: BandcampInfluenceSourceFilter
    @Binding var unheardOnly: Bool
    @Binding var tagSlug: String?
    let tags: [BandcampTag]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Picker(String(localized: "Format"), selection: self.$format) {
                    ForEach(BandcampInfluenceFormatFilter.allCases) { format in
                        Text(format.label).tag(format)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()

                Picker(String(localized: "Period"), selection: self.$period) {
                    ForEach(BandcampInfluencePeriod.allCases) { period in
                        Text(period.label).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Picker(String(localized: "Source"), selection: self.$source) {
                    ForEach(BandcampInfluenceSourceFilter.allCases) { source in
                        Text(source.label).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Toggle(isOn: self.$unheardOnly) {
                    Label(String(localized: "Unheard only"), systemImage: "eye.slash")
                }
                .toggleStyle(.button)
            }
            .padding(8)
            .compatGlass(in: .capsule)

            if !self.tags.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Tags in your feed"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(self.tags) { tag in
                                self.chip(for: tag)
                            }
                        }
                    }
                }
            }
        }
    }

    private func chip(for tag: BandcampTag) -> some View {
        let isActive = self.tagSlug == tag.slug
        return Button(tag.name) {
            withAnimation(AppAnimation.quick) {
                self.tagSlug = isActive ? nil : tag.slug
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isActive ? BandcampStyle.accent : Color.secondary.opacity(0.12), in: .capsule)
        .foregroundStyle(isActive ? .white : .primary)
        .contextMenu {
            Button(String(localized: "Explore this tag"), systemImage: "safari") {
                BandcampNavigator.shared.push(.tag(tag))
            }
        }
    }
}
