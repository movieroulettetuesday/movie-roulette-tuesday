import SwiftUI
import UIKit
import UniformTypeIdentifiers
import MRTCore

/// 1.2 parity: Letterboxd import (iPhone and iPad; approved mockups
/// iphone-letterboxd / ipad-letterboxd). Reads the picked export ZIP or CSVs
/// on the device, runs the shared fill-only match, saves in one write, then
/// shows this report. Same rules and copy as Android, in Apple title case.
enum LetterboxdImporter {
    /// The system picker: the export ZIP or its CSVs, several at once.
    static let contentTypes: [UTType] = [.zip, .commaSeparatedText, .plainText, .text]
    /// A Letterboxd export is a few MB at most; anything far bigger isn't one.
    static let maxFileBytes = 64 << 20

    /// Reads picked files (security-scoped URLs from `.fileImporter`).
    static func read(_ urls: [URL]) -> [(name: String, data: Data)] {
        urls.compactMap { url in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= maxFileBytes, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
            return (url.lastPathComponent, data)
        }
    }

    /// Parses, matches and saves. Returns the report to show.
    @MainActor
    static func run(texts: [LetterboxdCSV.Kind: String], catalog: MovieCatalog,
                    personal: PersonalRatingsStore, taste: TasteStore) -> LetterboxdReport {
        guard !texts.isEmpty else { return .empty }
        let result = taste.letterboxdImport(catalog: catalog, ratings: personal.ratings, files: LetterboxdCSV.files(texts))
        personal.importLetterboxd(result)
        return LetterboxdReport(result)
    }
}

extension LetterboxdReport: Identifiable {
    public var id: String { "\(noFiles)|\(ratings)|\(watched)|\(watchlist)|\(skippedNotForMe)|\(notOnShow.count)" }
}

struct LetterboxdReportSheet: View {
    let report: LetterboxdReport
    @Environment(\.dismiss) private var dismiss

    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    Text(report.summary)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("letterboxd-summary")
                    if let skipped = report.skippedLine {
                        Text(skipped)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("letterboxd-skipped")
                    }
                    if let header = report.notOnShowHeader {
                        VStack(alignment: .leading, spacing: DS.Space.xs) {
                            Text(header)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Text(report.notOnShowList)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("letterboxd-unmatched")
                        }
                        .padding(.top, DS.Space.s)
                    }
                    Text(LetterboxdReport.footnote(device: device))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, DS.Space.s)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Space.xl)
                .padding(.vertical, DS.Space.l)
            }
            .navigationTitle(report.noFiles ? LetterboxdReport.noFilesTitle : LetterboxdReport.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("letterboxd-done")
                }
            }
        }
        .presentationDetents(report.notOnShow.isEmpty ? [.medium] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("letterboxd-report")
    }
}
