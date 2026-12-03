import Foundation
@testable import MovieRouletteTuesday
@testable import MRTCore
import MRTShared

/// Runs the shared taste-model case files (mrt-shared/personalization) against TasteModel.
/// Pass = equal JSON with numbers within 1e-6. Untagged cases run with the shipped decisions;
/// cases tagged with "decisions" run with that override (both must pass).
enum TasteCaseRunner {
    struct Failure: CustomStringConvertible {
        let file: String, name: String, detail: String
        var description: String { "\(file) / \(name): \(detail)" }
    }

    static let caseFiles = ["ranking-cases.json", "related-cases.json", "spin-for-me-cases.json", "episode-cases.json",
                            "rows-cases.json", "reset-cases.json", "letterboxd-cases.json", "offers-cases.json",
                            "why-line-cases.json"]

    static func load(_ dir: URL, _ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: dir.appendingPathComponent(name))
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    static func decode<T: Decodable>(_ type: T.Type, _ any: Any?) throws -> T {
        let data = try JSONSerialization.data(withJSONObject: any ?? NSNull(), options: [.fragmentsAllowed])
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func json<T: Encodable>(_ value: T) throws -> Any {
        let data = try JSONEncoder().encode(value)
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    static func isBool(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }

    /// nil when equal; otherwise a path and the two values.
    static func diff(_ a: Any, _ b: Any, _ path: String = "$") -> String? {
        switch (a, b) {
        case (is NSNull, is NSNull): return nil
        case let (x as NSNumber, y as NSNumber):
            if isBool(x) != isBool(y) { return "\(path): \(x) vs \(y)" }
            if isBool(x) { return x.boolValue == y.boolValue ? nil : "\(path): \(x) vs \(y)" }
            return abs(x.doubleValue - y.doubleValue) <= 1e-6 ? nil : "\(path): \(x) vs \(y)"
        case let (x as String, y as String): return x == y ? nil : "\(path): \(x) vs \(y)"
        case let (x as [Any], y as [Any]):
            if x.count != y.count { return "\(path): count \(x.count) vs \(y.count)" }
            for i in x.indices { if let d = diff(x[i], y[i], "\(path)[\(i)]") { return d } }
            return nil
        case let (x as [String: Any], y as [String: Any]):
            if Set(x.keys) != Set(y.keys) { return "\(path): keys \(x.keys.sorted()) vs \(y.keys.sorted())" }
            for k in x.keys.sorted() { if let d = diff(x[k]!, y[k]!, "\(path).\(k)") { return d } }
            return nil
        default: return "\(path): \(a) vs \(b)"
        }
    }

    static func decisions(_ c: [String: Any]) throws -> TasteModel.Decisions {
        var d = TasteModel.Decisions.shipped
        if let o = c["decisions"] as? [String: Any] {
            if let v = o["onboardingExistingUsers"] as? String { d.onboardingExistingUsers = v }
            if let v = o["rewatchDefault"] as? Bool { d.rewatchDefault = v }
            if let v = o["includeOffCatalog"] as? Bool { d.includeOffCatalog = v }
        }
        return d
    }

    /// Runs every case in `file`. Returns (cases run, failures).
    static func run(file: String, in dir: URL) throws -> (Int, [Failure]) {
        let doc = try load(dir, file)
        let fixtureObj: Any = try doc["catalog"] ?? load(dir, "fixture.json")
        let catalog = try decode(TasteCatalog.self, fixtureObj)
        let fixture = fixtureObj as! [String: Any]
        let byId = Dictionary(catalog.movies.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var links: [String: String] = [:]
        for (k, v) in (fixture["offerLinks"] as? [String: Any]) ?? [:] where !k.hasPrefix("_") { links[k] = v as? String }
        var banned: [String] = []
        if file == "why-line-cases.json" {
            let b = try load(dir, "banned-phrases.json")
            banned = b["patterns"] as? [String] ?? []
        }
        var failures: [Failure] = [], count = 0
        func check(_ name: String, _ got: Any, _ want: Any?) {
            count += 1
            if let d = diff(got, want ?? NSNull()) { failures.append(Failure(file: file, name: name, detail: d)) }
        }
        let groups: [(String, [[String: Any]])] = [("cases", doc["cases"] as? [[String: Any]] ?? [])]
            + (file == "rows-cases.json" ? [("reminderCases", doc["reminderCases"] as? [[String: Any]] ?? [])] : [])
        for (group, cases) in groups {
            for c in cases {
                let name = c["name"] as? String ?? "?"
                let dec = try decisions(c)
                let state = try decode(TasteState.self, c["state"] ?? [String: Any]())
                let now = (c["nowDay"] as? NSNumber)?.doubleValue ?? 0
                let seed = (c["seed"] as? NSNumber)?.intValue ?? 0
                let input = c["input"] as? [String: Any] ?? [:]
                let got: Any
                switch (file, group) {
                case ("ranking-cases.json", _):
                    got = try json(TasteModel.rank(catalog, state, nowDay: now, seed: seed, limit: 10, decisions: dec))
                case ("related-cases.json", _):
                    got = try json(TasteModel.related(catalog, state, movieId: input["movieId"] as! String, nowDay: now,
                                                      seed: seed, decisions: dec))
                case ("spin-for-me-cases.json", _):
                    got = try json(TasteModel.spinForMe(catalog, state, nowDay: now, seed: seed, decisions: dec))
                case ("episode-cases.json", _):
                    got = try json(TasteModel.rankEpisodes(catalog, state, nowDay: now, decisions: dec))
                case ("rows-cases.json", "cases"):
                    got = try json(TasteModel.rows(catalog, state, nowDay: now, seed: seed, decisions: dec))
                case ("rows-cases.json", _):
                    let up = try decode([TasteUpcoming].self, input["upcoming"] ?? [Any]())
                    got = try json(TasteModel.reminder(catalog, state, nowDay: now, upcoming: up, seed: seed, decisions: dec))
                case ("reset-cases.json", _):
                    got = try json(TasteModel.resetTaste(state))
                case ("letterboxd-cases.json", _):
                    got = try json(TasteModel.letterboxdImport(catalog, state, files: try decode(LetterboxdFiles.self, input)))
                case ("offers-cases.json", _):
                    got = try json(TasteModel.offers(byId[input["movieId"] as! String]!, services: input["services"] as? [String] ?? [],
                                                     today: input["today"] as! String, offerLinks: links))
                case ("why-line-cases.json", _):
                    got = try json(TasteModel.validateWhy(input["text"] as! String, ctx: try decode(WhyContext.self, input["ctx"]),
                                                          bannedPatterns: banned))
                default: continue
                }
                check("\(group): \(name)", got, c["expected"])
            }
        }
        return (count, failures)
    }
}
