import SwiftUI

struct PressingCompareView: View {
    let releases: [DiscogsRelease]

    private struct Row: Identifiable {
        let id: String
        let title: String
        let values: [String]

        var differs: Bool {
            Set(self.values).count > 1
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    Text(verbatim: "")
                    ForEach(self.releases) { release in
                        Text(verbatim: "#\(release.id)")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(minWidth: 150, alignment: .leading)
                    }
                }
                Divider()
                ForEach(self.rows) { row in
                    GridRow {
                        Text(row.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        ForEach(Array(row.values.enumerated()), id: \.offset) { _, value in
                            Text(value.isEmpty ? "–" : value)
                                .font(.system(size: 11))
                                .foregroundStyle(row.differs ? .primary : .tertiary)
                                .lineLimit(3)
                                .frame(minWidth: 150, maxWidth: 220, alignment: .leading)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(row.differs ? Color.yellow.opacity(0.15) : Color.clear, in: .rect(cornerRadius: 4))
                        }
                    }
                }
            }
            .padding(12)
        }
        .compatGlass(in: .rect(cornerRadius: 12))
    }

    private var rows: [Row] {
        let runouts: (DiscogsRelease, Int) -> String = { release, index in
            let values = release.runouts
            return index < values.count ? values[index].value : ""
        }
        let row: (String, String, (DiscogsRelease) -> String) -> Row = { id, title, value in
            Row(id: id, title: title, values: self.releases.map(value))
        }
        return [
            row("catno", String(localized: "Catalogue number")) { $0.catalogNumbers.joined(separator: ", ") },
            row("label", String(localized: "Label")) { $0.labelName ?? "" },
            row("country", String(localized: "Country")) { $0.country ?? "" },
            row("year", String(localized: "Year")) { $0.yearText ?? "" },
            row("format", String(localized: "Format")) { $0.formatSummary },
            row("colour", String(localized: "Colour")) { $0.colourText ?? "" },
            row("barcode", String(localized: "Barcode")) { $0.normalizedBarcodes.sorted().joined(separator: ", ") },
            row("runoutA", String(localized: "Runout A")) { runouts($0, 0) },
            row("runoutB", String(localized: "Runout B")) { runouts($0, 1) },
            row("notes", String(localized: "Notes")) { String(($0.notes ?? "").prefix(120)) },
        ]
    }
}
