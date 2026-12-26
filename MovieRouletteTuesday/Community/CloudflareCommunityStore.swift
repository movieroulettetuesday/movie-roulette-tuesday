import Foundation
import MRTCore

/// `CommunityStore` backed by the Cloudflare Workers community API
/// (`https://mrt-community.themrtpodcast.workers.dev`). Matches
/// `backend/contract/openapi.yaml`. The base URL and `URLSession` are
/// injectable so unit tests never hit the live server.
actor CloudflareCommunityStore: CommunityStore {
    static let defaultBaseURL = URL(string: "https://mrt-community.themrtpodcast.workers.dev")!
    static let requestTimeout: TimeInterval = 20
    static let resourceTimeout: TimeInterval = 45
    static let unreachableMessage = "Couldn’t reach the show’s server. Try again later."

    static func voteRecordName(pollId: String) -> String { "vote-\(pollId)" }
    static func ratingRecordName(movieId: String) -> String { "rating-\(movieId)" }

    private let baseURL: URL
    private let session: URLSession
    private let secrets: any InstallSecretStoring
    private let defaults: UserDefaults
    private var registered = false
    private var ownVotes: [String: String]
    private var ownRatings: [String: Int]
    private var etagCache: [String: CachedGET] = [:]

    private static let ownVotesKey = "community.cf.ownVotes"
    private static let ownRatingsKey = "community.cf.ownRatings"

    private struct CachedGET {
        var etag: String
        var data: Data
    }

    init(
        baseURL: URL = CloudflareCommunityStore.defaultBaseURL,
        session: URLSession? = nil,
        secrets: any InstallSecretStoring = KeychainInstallSecretStore(),
        defaults: UserDefaults = .standard
    ) {
        self.baseURL = baseURL
        self.session = session ?? Self.makeSession()
        self.secrets = secrets
        self.defaults = defaults
        self.ownVotes = Self.loadMap(Self.ownVotesKey, from: defaults) ?? [:]
        self.ownRatings = Self.loadMap(Self.ownRatingsKey, from: defaults) ?? [:]
    }

    static func makeSession(protocolClasses: [AnyClass]? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = requestTimeout
        config.timeoutIntervalForResource = resourceTimeout
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return URLSession(configuration: config)
    }

    func accountStatus() async -> CommunityAccountStatus {
        .available
    }

    // MARK: Votes

    @discardableResult
    func submitVote(pollId: String, option: String) async throws -> String {
        let body = try JSONEncoder().encode(VoteBody(option: option))
        let data = try await authorizedJSON(method: "PUT", path: "/v1/polls/\(encodePath(pollId))/vote", body: body)
        let decoded = try decode(VoteResponse.self, from: data)
        ownVotes[pollId] = decoded.option
        persistOwn()
        invalidateGET("/v1/polls/\(encodePath(pollId))")
        return Self.voteRecordName(pollId: pollId)
    }

    func deleteVote(pollId: String) async throws {
        _ = try await authorizedJSON(method: "DELETE", path: "/v1/polls/\(encodePath(pollId))/vote", body: nil)
        ownVotes[pollId] = nil
        persistOwn()
        invalidateGET("/v1/polls/\(encodePath(pollId))")
    }

    func fetchVotes(pollId: String) async throws -> [String: String] {
        let data = try await getJSON(path: "/v1/polls/\(encodePath(pollId))")
        let tally = try decode(PollTally.self, from: data)
        return Self.expandVotes(counts: tally.counts, pollId: pollId, ownOption: ownVotes[pollId])
    }

    func myVote(pollId: String) async throws -> String? {
        ownVotes[pollId]
    }

    // MARK: Ratings

    @discardableResult
    func submitRating(movieId: String, halfStars: Int) async throws -> String {
        guard HalfStars.range.contains(halfStars) else { throw CommunityError.invalidStars }
        let body = try JSONEncoder().encode(RatingBody(halfStars: halfStars))
        let data = try await authorizedJSON(
            method: "PUT", path: "/v1/movies/\(encodePath(movieId))/rating", body: body
        )
        let decoded = try decode(PutRatingResponse.self, from: data)
        ownRatings[movieId] = decoded.halfStars
        persistOwn()
        invalidateGET("/v1/movies/\(encodePath(movieId))/ratings")
        invalidateGET("/v1/ratings/summary")
        return Self.ratingRecordName(movieId: movieId)
    }

    @discardableResult
    func deleteRating(movieId: String) async throws -> String {
        _ = try await authorizedJSON(method: "DELETE", path: "/v1/movies/\(encodePath(movieId))/rating", body: nil)
        ownRatings[movieId] = nil
        persistOwn()
        invalidateGET("/v1/movies/\(encodePath(movieId))/ratings")
        invalidateGET("/v1/ratings/summary")
        return Self.ratingRecordName(movieId: movieId)
    }

    func fetchRatings(movieId: String) async throws -> [String: Int] {
        let data = try await getJSON(path: "/v1/movies/\(encodePath(movieId))/ratings")
        let summary = try decode(MovieRatingsResponse.self, from: data)
        return Self.expandRatings(histogram: summary.histogram, movieId: movieId, ownHalfStars: ownRatings[movieId])
    }

    func fetchAllRatings(movieIds: [String]) async throws -> [String: ListenerRatingEntry] {
        let wanted = Set(movieIds)
        guard !wanted.isEmpty else { return [:] }
        let data = try await getJSON(path: "/v1/ratings/summary")
        let summary = try decode(RatingsSummaryAllResponse.self, from: data)
        var out: [String: ListenerRatingEntry] = [:]
        for (movieId, movie) in summary.movies where wanted.contains(movieId) {
            let expanded = Self.expandRatings(
                histogram: movie.histogram, movieId: movieId, ownHalfStars: ownRatings[movieId]
            )
            for (name, half) in expanded {
                out[name] = ListenerRatingEntry(movieId: movieId, halfStars: half)
            }
        }
        return out
    }

    func myRating(movieId: String) async throws -> Int? {
        ownRatings[movieId]
    }

    // MARK: Suggestions

    func submitSuggestion(_ suggestion: InAppSuggestion, appVersion: String) async throws {
        guard suggestion.isValid else { throw CommunityError.service("Add a movie title.") }
        var payload: [String: String] = ["title": suggestion.trimmedTitle]
        if let category = suggestion.trimmedCategory { payload["category"] = category }
        if !suggestion.trimmedNote.isEmpty { payload["note"] = suggestion.trimmedNote }
        if !suggestion.trimmedCreditName.isEmpty { payload["creditName"] = suggestion.trimmedCreditName }
        let version = appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !version.isEmpty { payload["appVersion"] = version }
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await authorizedJSON(method: "POST", path: "/v1/suggestions", body: body, expected: [201])
    }

    // MARK: Mail

    func submitMail(_ mail: ListenerMail, appVersion: String) async throws {
        guard mail.isValid else { throw CommunityError.service(mail.validationMessage) }
        var payload: [String: String] = ["message": mail.trimmedMessage]
        if !mail.trimmedSubject.isEmpty { payload["subject"] = mail.trimmedSubject }
        if !mail.trimmedCreditName.isEmpty { payload["creditName"] = mail.trimmedCreditName }
        let version = appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !version.isEmpty { payload["appVersion"] = version }
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await authorizedJSON(method: "POST", path: "/v1/mail", body: body, expected: [201])
    }

    // MARK: Delete me

    func deleteMyData() async throws {
        if (try? secrets.loadSecret()) != nil {
            do {
                _ = try await authorizedJSON(method: "DELETE", path: "/v1/me", body: nil, retryOnUnauthorized: true)
            } catch CommunityError.notSignedIn {
                // Already gone on the server; still wipe local identity.
            }
        }
        try wipeLocalIdentity()
    }

    /// Clears the Keychain secret and cached votes/ratings without calling the server.
    func wipeLocalIdentity() throws {
        try secrets.deleteSecret()
        registered = false
        ownVotes = [:]
        ownRatings = [:]
        persistOwn()
        etagCache.removeAll()
    }

    // MARK: Identity

    /// Loads the install secret, generating and storing one on first write.
    private func ensureSecret() throws -> String {
        if let existing = try secrets.loadSecret(), CommunityInstallSecret.isValidBearerSecret(existing) {
            return existing
        }
        let secret = try CommunityInstallSecret.generate()
        try secrets.saveSecret(secret)
        registered = false
        return secret
    }

    private func register(secret: String) async throws {
        let hash = CommunityInstallSecret.installHash(for: secret)
        let body = try JSONEncoder().encode(RegisterBody(installHash: hash))
        _ = try await sendJSON(method: "POST", path: "/v1/register", body: body, bearer: nil, expected: [201])
        registered = true
    }

    // MARK: HTTP

    private func authorizedJSON(
        method: String,
        path: String,
        body: Data?,
        expected: Set<Int> = [200],
        retryOnUnauthorized: Bool = true
    ) async throws -> Data {
        let secret = try ensureSecret()
        if !registered {
            try await register(secret: secret)
        }
        do {
            return try await sendJSON(method: method, path: path, body: body, bearer: secret, expected: expected)
        } catch CommunityError.notSignedIn where retryOnUnauthorized {
            registered = false
            try await register(secret: secret)
            return try await sendJSON(method: method, path: path, body: body, bearer: secret, expected: expected)
        }
    }

    private func getJSON(path: String) async throws -> Data {
        var request = try makeRequest(method: "GET", path: path, body: nil, bearer: nil)
        if let cached = etagCache[path] {
            request.setValue(cached.etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await perform(request)
        if response.statusCode == 304, let cached = etagCache[path] {
            return cached.data
        }
        try throwIfNeeded(data: data, response: response, expected: [200])
        if let etag = response.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
            etagCache[path] = CachedGET(etag: etag, data: data)
        }
        return data
    }

    private func sendJSON(
        method: String,
        path: String,
        body: Data?,
        bearer: String?,
        expected: Set<Int>
    ) async throws -> Data {
        let request = try makeRequest(method: method, path: path, body: body, bearer: bearer)
        let (data, response) = try await perform(request)
        try throwIfNeeded(data: data, response: response, expected: expected)
        return data
    }

    private func makeRequest(method: String, path: String, body: Data?, bearer: String?) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
            throw CommunityError.service(Self.unreachableMessage)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CommunityError.service(Self.unreachableMessage)
            }
            return (data, http)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as CommunityError {
            throw error
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CommunityError.offline
        } catch {
            throw CommunityError.service(Self.unreachableMessage)
        }
    }

    private func throwIfNeeded(data: Data, response: HTTPURLResponse, expected: Set<Int>) throws {
        if expected.contains(response.statusCode) { return }
        let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
        let retry = envelope?.retryAfter
            ?? response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
        switch response.statusCode {
        case 401:
            throw CommunityError.notSignedIn
        case 400:
            if envelope?.error == "invalid_option" { throw CommunityError.invalidOption }
            if envelope?.error == "invalid_stars" { throw CommunityError.invalidStars }
            throw CommunityError.service(envelope?.message ?? Self.unreachableMessage)
        case 429:
            throw CommunityError.busy(retryAfter: retry)
        case 404, 405:
            throw CommunityError.notSetUp
        default:
            throw CommunityError.service(Self.unreachableMessage)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CommunityError.service(Self.unreachableMessage)
        }
    }

    private func encodePath(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
    }

    private func invalidateGET(_ path: String) {
        etagCache[path] = nil
    }

    private func persistOwn() {
        Self.saveMap(ownVotes, Self.ownVotesKey, to: defaults)
        Self.saveMap(ownRatings, Self.ownRatingsKey, to: defaults)
    }

    private static func loadMap<V: Decodable>(_ key: String, from defaults: UserDefaults) -> [String: V]? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: V].self, from: $0) }
    }

    private static func saveMap<V: Encodable>(_ value: [String: V], _ key: String, to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    /// Rebuild a recordName -> option map from the server tally. When this
    /// install has a vote, one matching count is reserved under the stable
    /// own record name so `CommunityMerge` never double-counts.
    static func expandVotes(counts: [String: Int], pollId: String, ownOption: String?) -> [String: String] {
        var remaining = counts
        if let ownOption, let n = remaining[ownOption], n > 0 {
            remaining[ownOption] = n - 1
        }
        var votes: [String: String] = [:]
        var index = 0
        for option in remaining.keys.sorted() {
            let count = remaining[option] ?? 0
            for _ in 0..<count {
                votes["tally-\(pollId)-\(index)"] = option
                index += 1
            }
        }
        if let ownOption {
            votes[voteRecordName(pollId: pollId)] = ownOption
        }
        return votes
    }

    static func expandRatings(histogram: [Int], movieId: String, ownHalfStars: Int?) -> [String: Int] {
        var buckets = histogram.count == 10 ? histogram : Array(repeating: 0, count: 10)
        if let ownHalfStars, HalfStars.range.contains(ownHalfStars), buckets[ownHalfStars - 1] > 0 {
            buckets[ownHalfStars - 1] -= 1
        }
        var ratings: [String: Int] = [:]
        var index = 0
        for (offset, count) in buckets.enumerated() {
            let half = offset + 1
            for _ in 0..<count {
                ratings["hist-\(movieId)-\(index)"] = half
                index += 1
            }
        }
        if let ownHalfStars, HalfStars.range.contains(ownHalfStars) {
            ratings[ratingRecordName(movieId: movieId)] = ownHalfStars
        }
        return ratings
    }
}

// MARK: - Contract JSON

private struct RegisterBody: Encodable {
    var installHash: String
}

private struct VoteBody: Encodable {
    var option: String
}

private struct RatingBody: Encodable {
    var halfStars: Int
}

struct CommunityErrorEnvelope: Decodable, Equatable {
    var error: String
    var message: String
    var retryAfter: Int?
}

private typealias ErrorEnvelope = CommunityErrorEnvelope

struct PollTally: Decodable, Equatable {
    var pollId: String
    var counts: [String: Int]
    var total: Int
}

private struct VoteResponse: Decodable {
    var pollId: String
    var counts: [String: Int]
    var total: Int
    var option: String
}

struct MovieRatingsSummary: Decodable, Equatable {
    var count: Int
    var averageHalfStars: Double?
    var histogram: [Int]
}

private struct MovieRatingsResponse: Decodable {
    var movieId: String
    var count: Int
    var averageHalfStars: Double?
    var histogram: [Int]
}

private struct PutRatingResponse: Decodable {
    var movieId: String
    var count: Int
    var averageHalfStars: Double?
    var histogram: [Int]
    var halfStars: Int
}

struct RatingsSummaryAllResponse: Decodable, Equatable {
    var movies: [String: MovieRatingsSummary]
}

struct DeleteMeResponse: Decodable, Equatable {
    var deleted: Bool
    var removed: Removed

    struct Removed: Decodable, Equatable {
        var votes: Int
        var ratings: Int
        var inbox: Int
    }
}

struct RegisterResponse: Decodable, Equatable {
    var registered: Bool
}

struct InboxCreatedResponse: Decodable, Equatable {
    var id: String
    var kind: String
    var created: Int
}
