import Foundation
#if canImport(Compression)
import Compression
#endif

/// Letterboxd import (1.2): the export ZIP, or its `ratings.csv` /
/// `watched.csv` / `watchlist.csv`. Parsing is local; matching and fill-only
/// rules are the shared `TasteModel.letterboxdImport` (catalog movies only,
/// Not for Me is respected, nothing is overwritten). Nothing leaves the device.
/// Same rules and strings as Android `LetterboxdImport.kt`.
public enum LetterboxdCSV {
    public enum Kind: String, CaseIterable, Sendable {
        case ratings, watched, watchlist
        public var fileName: String { rawValue + ".csv" }
    }

    /// RFC 4180: quoted fields, doubled quotes, commas and newlines inside
    /// quotes, CRLF, a BOM. Blank rows are dropped.
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text.unicodeScalars)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.unicodeScalars.append("\""); i += 1 } else { quoted = false }
                } else {
                    field.unicodeScalars.append(c)
                }
            } else {
                switch c {
                case "\"": quoted = true
                case ",": row.append(field); field = ""
                case "\r": break
                case "\n": row.append(field); field = ""; rows.append(row); row = []
                default: field.unicodeScalars.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    }

    /// Rows by header name; files without Name and Year give nothing. Ratings
    /// rows need a numeric Rating.
    public static func rows(_ text: String, kind: Kind) -> [LetterboxdRow] {
        let all = parse(text)
        guard let head = all.first?.map({ $0.trimmingCharacters(in: .whitespaces) }) else { return [] }
        guard let n = head.firstIndex(of: "Name"), let y = head.firstIndex(of: "Year") else { return [] }
        let r = head.firstIndex(of: "Rating")
        if kind == .ratings, r == nil { return [] }
        func cell(_ cells: [String], _ i: Int?) -> String? {
            guard let i, i < cells.count else { return nil }
            return cells[i]
        }
        return all.dropFirst().compactMap { cells in
            guard let name = cell(cells, n), !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let rating = cell(cells, r).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            if kind == .ratings, Double(rating?.trimmingCharacters(in: .whitespaces) ?? "") == nil { return nil }
            return LetterboxdRow(Name: name, Year: cell(cells, y) ?? "", Rating: rating)
        }
    }

    /// Loose CSVs are recognised by file name.
    public static func kind(ofFileName name: String) -> Kind? {
        let last = (name as NSString).lastPathComponent.lowercased()
        return Kind.allCases.first { $0.fileName == last }
    }

    public static func files(_ texts: [Kind: String]) -> LetterboxdFiles {
        LetterboxdFiles(ratings: texts[.ratings].map { rows($0, kind: .ratings) } ?? [],
                        watched: texts[.watched].map { rows($0, kind: .watched) } ?? [],
                        watchlist: texts[.watchlist].map { rows($0, kind: .watchlist) } ?? [])
    }

    public static func isZip(_ data: Data) -> Bool { data.starts(with: [0x50, 0x4B, 0x03, 0x04]) }

    /// Reads a picked file: a ZIP (top-level Letterboxd files only) or a CSV
    /// recognised by name. Later picks replace earlier ones of the same kind.
    public static func texts(fromFiles picked: [(name: String, data: Data)]) -> [Kind: String] {
        var out: [Kind: String] = [:]
        for file in picked {
            if isZip(file.data) {
                out.merge(readZip(file.data)) { _, new in new }
            } else if let kind = kind(ofFileName: file.name) {
                out[kind] = String(decoding: file.data, as: UTF8.self)
            }
        }
        return out
    }

    /// Only the export's top-level files count (`likes/films.csv` etc. are
    /// ignored). Stored and deflated entries; anything else is skipped.
    public static func readZip(_ data: Data) -> [Kind: String] {
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 2 <= b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 4 <= b.count ? u16(o) | u16(o + 2) << 16 : 0 }
        // End of central directory: last "PK\u{5}\u{6}" within the final 64 KB + 22.
        guard b.count >= 22 else { return [:] }
        var eocd = -1
        var o = b.count - 22
        let floor = max(0, b.count - 22 - 65_535)
        while o >= floor {
            if b[o] == 0x50, b[o + 1] == 0x4B, b[o + 2] == 0x05, b[o + 3] == 0x06 { eocd = o; break }
            o -= 1
        }
        guard eocd >= 0 else { return [:] }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        var out: [Kind: String] = [:]
        for _ in 0..<count {
            guard p + 46 <= b.count, u32(p) == 0x0201_4B50 else { break }
            let method = u16(p + 10)
            let compSize = u32(p + 20), size = u32(p + 24)
            let nameLen = u16(p + 28), extraLen = u16(p + 30), commentLen = u16(p + 32)
            let local = u32(p + 42)
            let name = String(decoding: b[(p + 46)..<min(b.count, p + 46 + nameLen)], as: UTF8.self)
            p += 46 + nameLen + extraLen + commentLen
            let trimmed = name.drop { $0 == "/" }
            guard !trimmed.hasSuffix("/"), !trimmed.contains("/"), let kind = kind(ofFileName: String(trimmed)) else { continue }
            guard local + 30 <= b.count, u32(local) == 0x0403_4B50 else { continue }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + compSize <= b.count else { continue }
            let raw = Array(b[start..<(start + compSize)])
            switch method {
            case 0: out[kind] = String(decoding: raw, as: UTF8.self)
            case 8: if let d = inflate(raw, size: size) { out[kind] = String(decoding: d, as: UTF8.self) }
            default: continue
            }
        }
        return out
    }

    static func inflate(_ raw: [UInt8], size: Int) -> [UInt8]? {
        #if canImport(Compression)
        guard size > 0 else { return [] }
        guard size <= 64 << 20 else { return nil }  // a Letterboxd CSV is far smaller
        var dst = [UInt8](repeating: 0, count: size)
        let n = dst.withUnsafeMutableBufferPointer { d in
            raw.withUnsafeBufferPointer { s in
                compression_decode_buffer(d.baseAddress!, size, s.baseAddress!, raw.count, nil, COMPRESSION_ZLIB)
            }
        }
        return n == size ? dst : nil
        #else
        return nil
        #endif
    }
}

/// The import report (Android `LetterboxdReport`, Apple title case and
/// "iPhone"/"iPad" in the footnote).
public struct LetterboxdReport: Equatable, Identifiable, Sendable {
    public static let unmatchedCap = 50
    public static let noFilesTitle = "Nothing to Import"
    public static let title = "Letterboxd Import"
    public static let noFilesMessage = "That file isn’t a Letterboxd export. Pick the ZIP from letterboxd.com › Settings › Import & Export, or its ratings.csv, watched.csv or watchlist.csv."
    public static let addedNothing = "Everything from Letterboxd that’s on the show is already in the app."

    public var noFiles: Bool
    public var ratings: Int
    public var watched: Int
    public var watchlist: Int
    /// Distinct movies skipped because they're marked Not for Me.
    public var skippedNotForMe: Int
    /// "Name (Year)", distinct, in file order.
    public var notOnShow: [String]
    /// A fresh id per import, so the same counts twice still present the sheet.
    public let id = UUID()

    public static let empty = LetterboxdReport(noFiles: true, ratings: 0, watched: 0, watchlist: 0, skippedNotForMe: 0, notOnShow: [])

    public init(noFiles: Bool, ratings: Int, watched: Int, watchlist: Int, skippedNotForMe: Int, notOnShow: [String]) {
        self.noFiles = noFiles; self.ratings = ratings; self.watched = watched; self.watchlist = watchlist
        self.skippedNotForMe = skippedNotForMe; self.notOnShow = notOnShow
    }

    public init(_ result: LetterboxdImportResult) {
        var seen = Set<String>()
        let names = result.unmatched.map { "\($0.Name) (\($0.Year))" }.filter { seen.insert($0).inserted }
        self.init(noFiles: false, ratings: result.added.halfStars, watched: result.added.watched,
                  watchlist: result.added.wantToWatch,
                  skippedNotForMe: Set(result.skipped.filter { $0.reason == "notForMe" }.map(\.movieId)).count,
                  notOnShow: names)
    }

    public var summary: String {
        if noFiles { return Self.noFilesMessage }
        let parts = [Self.plural(ratings, "rating"), Self.plural(watched, "watched movie"), Self.plural(watchlist, "watchlist pick")]
            .compactMap { $0 }
        return parts.isEmpty ? Self.addedNothing : "Added " + parts.joined(separator: ", ") + "."
    }

    public var skippedLine: String? {
        switch skippedNotForMe {
        case 0: return nil
        case 1: return "1 movie you marked Not for Me was left alone."
        default: return "\(skippedNotForMe) movies you marked Not for Me were left alone."
        }
    }

    public var notOnShowHeader: String? { notOnShow.isEmpty ? nil : "Not on the show yet (\(notOnShow.count))" }

    public var notOnShowList: String {
        notOnShow.prefix(Self.unmatchedCap).joined(separator: "\n") + (notOnShow.count > Self.unmatchedCap ? "\n…" : "")
    }

    public static func footnote(device: String) -> String {
        "Read on your \(device). Nothing is sent, and nothing you already had was changed."
    }

    static func plural(_ n: Int, _ word: String) -> String? {
        n == 0 ? nil : n == 1 ? "1 \(word)" : "\(n) \(word)s"
    }
}

public extension PersonalRatings {
    /// The entries a Letterboxd import filled in (fill-only: existing values
    /// win, so this only ever adds). Not for Me entries are never touched.
    func letterboxdChanges(_ result: LetterboxdImportResult) -> [String: (halfStars: Int?, status: WatchStatus?)] {
        var out: [String: (halfStars: Int?, status: WatchStatus?)] = [:]
        for (id, e) in result.personal where e.notInterested != true {
            let status = e.status.flatMap(WatchStatus.init(rawValue:))
            let cur = entry(for: id)
            if cur?.halfStars == e.halfStars, cur?.status == status { continue }
            out[id] = (e.halfStars, status)
        }
        return out
    }

    /// Applies `letterboxdChanges` in one pass. Returns how many movies changed.
    @discardableResult
    mutating func applyLetterboxd(_ result: LetterboxdImportResult, now: Date = Date()) -> Int {
        let changes = letterboxdChanges(result)
        for (id, c) in changes {
            if c.halfStars != halfStars(for: id) { setHalfStars(c.halfStars, for: id, now: now) }
            if c.status != status(for: id) { setStatus(c.status, for: id, now: now) }
        }
        return changes.count
    }
}
