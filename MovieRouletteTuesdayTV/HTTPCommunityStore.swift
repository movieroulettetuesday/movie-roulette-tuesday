import Foundation
import MRTCore

/// `CommunityStore` backed by the Phase A Cloudflare Worker at
/// `https://mrt-community.themrtpodcast.workers.dev`.
///
/// Reads are public. Writes register this install (`POST /v1/register` with
/// `sha256(secret)`) and send `Authorization: Bearer <secret>`. The secret
/// lives in a this-device-only, non-syncing Keychain item.
actor HTTPCommunityStore: CommunityStore {
    static let productionBaseURL = URL(string: "https://mrt-community.themrtpodcast.workers.dev")!

    private let baseURL: URL
    private let session: URLSession
    private let identity: InstallIdentityStore
    private var registeredSecret: String?

    init(
        baseURL: URL = HTTPCommunityStore.productionBaseURL,
        session: URLSession = .shared,
        identity: InstallIdentityStore = .shared
    ) {
        self.baseURL = baseURL
        self.session = session
        self.identity = identity
    }

    func accountStatus() async -> CommunityAccountStatus {
        do {
            try await ensureRegistered()
            return .available
        } catch let error as CommunityError {
            if case .offline = error {
                return .unavailable("You’re offline. Listener results will load when you’re back online.")
            }
            return .unavailable(error.localizedDescription)
        } catch {
            return .unavailable("The show’s server isn’t available right now.")
        }
    }

    @discardableResult
    func submitVote(pollId: String, option: String) async throws -> String {
        guard CommunityContract.isValidPollId(pollId) else {
            throw CommunityError.service("Invalid pollId.")
        }
        guard CommunityContract.isOptionAllowed(pollId: pollId, option: option) else {
            throw CommunityError.invalidOption
        }
        _ = try await sendWrite(
            method: "PUT",
            path: "/v1/polls/\(encodePath(pollId))/vote",
            body: ["option": option] as [String: Any],
            expected: 200
        )
        // Empty name: CommunityService merge must not add this vote on top of
        // the server tally, which already includes it.
        return ""
    }

    func fetchVotes(pollId: String) async throws -> [String: String] {
        guard CommunityContract.isValidPollId(pollId) else {
            throw CommunityError.service("Invalid pollId.")
        }
        let data = try await send(method: "GET", path: "/v1/polls/\(encodePath(pollId))", expected: 200)
        let tally = try decode(PollTallyDTO.self, from: data)
        return Self.expandVotes(pollId: pollId, counts: tally.counts)
    }

    func myVote(pollId: String) async throws -> String? {
        // The Worker does not expose per-install votes. CommunityService keeps
        // this device's vote in UserDefaults.
        nil
    }

    @discardableResult
    func submitRating(movieId: String, halfStars: Int) async throws -> String {
        guard CommunityContract.isValidMovieId(movieId) else {
            throw CommunityError.service("Invalid movieId.")
        }
        guard CommunityContract.isValidHalfStars(halfStars) else {
            throw CommunityError.invalidStars
        }
        _ = try await sendWrite(
            method: "PUT",
            path: "/v1/movies/\(encodePath(movieId))/rating",
            body: ["halfStars": halfStars] as [String: Any],
            expected: 200
        )
        return ""
    }

    @discardableResult
    func deleteRating(movieId: String) async throws -> String {
        guard CommunityContract.isValidMovieId(movieId) else {
            throw CommunityError.service("Invalid movieId.")
        }
        _ = try await sendWrite(
            method: "DELETE",
            path: "/v1/movies/\(encodePath(movieId))/rating",
            expected: 200
        )
        return ""
    }

    func fetchRatings(movieId: String) async throws -> [String: Int] {
        guard CommunityContract.isValidMovieId(movieId) else {
            throw CommunityError.service("Invalid movieId.")
        }
        let data = try await send(method: "GET", path: "/v1/movies/\(encodePath(movieId))/ratings", expected: 200)
        let summary = try decode(MovieRatingsDTO.self, from: data)
        return Self.expandRatings(movieId: movieId, histogram: summary.histogram)
    }

    func fetchAllRatings(movieIds: [String]) async throws -> [String: ListenerRatingEntry] {
        let wanted = Set(movieIds.filter(CommunityContract.isValidMovieId))
        guard !wanted.isEmpty else { return [:] }
        let data = try await send(method: "GET", path: "/v1/ratings/summary", expected: 200)
        let summary = try decode(RatingsSummaryDTO.self, from: data)
        var out: [String: ListenerRatingEntry] = [:]
        for (movieId, movie) in summary.movies where wanted.contains(movieId) {
            for (name, half) in Self.expandRatings(movieId: movieId, histogram: movie.histogram) {
                out[name] = ListenerRatingEntry(movieId: movieId, halfStars: half)
            }
        }
        return out
    }

    func myRating(movieId: String) async throws -> Int? { nil }

    func submitSuggestion(_ suggestion: InAppSuggestion, appVersion: String) async throws {
        if let problem = CommunityContract.validateSuggestion(
            title: suggestion.title,
            category: suggestion.category,
            note: suggestion.note,
            creditName: suggestion.creditName,
            appVersion: appVersion
        ) {
            throw CommunityError.service(problem)
        }
        var body: [String: Any] = [
            "title": suggestion.trimmedTitle,
            "note": suggestion.trimmedNote,
            "creditName": suggestion.trimmedCreditName,
            "appVersion": appVersion,
        ]
        if let category = suggestion.trimmedCategory { body["category"] = category }
        try await sendWrite(
            method: "POST",
            path: "/v1/suggestions",
            body: body,
            expected: 201
        )
    }

    func submitMail(_ mail: InAppListenerMail, appVersion: String) async throws {
        if let problem = CommunityContract.validateMail(
            message: mail.message,
            subject: mail.subject,
            creditName: mail.creditName,
            appVersion: appVersion
        ) {
            throw CommunityError.service(problem)
        }
        var body: [String: Any] = [
            "message": mail.trimmedMessage,
        ]
        if !mail.trimmedSubject.isEmpty { body["subject"] = mail.trimmedSubject }
        if !mail.trimmedCreditName.isEmpty { body["creditName"] = mail.trimmedCreditName }
        let trimmedVersion = appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedVersion.isEmpty { body["appVersion"] = trimmedVersion }
        _ = try await sendWrite(
            method: "POST",
            path: "/v1/mail",
            body: body,
            expected: 201
        )
    }

    /// `DELETE /v1/me`, then drop the local Keychain secret so the next write
    /// registers a fresh install.
    func deleteMyCommunityData() async throws {
        if let secret = try identity.loadSecret() {
            do {
                try await register(secret: secret)
                _ = try await send(method: "DELETE", path: "/v1/me", bearer: secret, expected: 200)
            } catch let error as CommunityError where error == .notSignedIn {
                // Already gone on the server; still clear local identity.
            }
        }
        registeredSecret = nil
        try identity.deleteSecret()
    }

    // MARK: Registration

    @discardableResult
    private func ensureRegistered() async throws -> String {
        let secret = try identity.loadOrCreateSecret()
        if registeredSecret == secret { return secret }
        try await register(secret: secret)
        registeredSecret = secret
        return secret
    }

    private func register(secret: String) async throws {
        let hash = InstallIdentityStore.installHash(for: secret)
        guard CommunityContract.isValidInstallHash(hash) else {
            throw CommunityError.service("installHash must be a 64-character lowercase hex SHA-256.")
        }
        _ = try await send(
            method: "POST",
            path: "/v1/register",
            body: ["installHash": hash] as [String: Any],
            expected: 201
        )
    }

    // MARK: HTTP

    /// Registers on first write. A 401 re-registers once with the same secret
    /// and retries, matching the install-secret contract.
    @discardableResult
    private func sendWrite(
        method: String,
        path: String,
        body: [String: Any]? = nil,
        expected: Int
    ) async throws -> Data {
        let secret = try await ensureRegistered()
        do {
            return try await send(
                method: method,
                path: path,
                body: body,
                bearer: secret,
                expected: expected
            )
        } catch let error as CommunityError where error == .notSignedIn {
            registeredSecret = nil
            try await register(secret: secret)
            registeredSecret = secret
            return try await send(
                method: method,
                path: path,
                body: body,
                bearer: secret,
                expected: expected
            )
        }
    }

    @discardableResult
    private func send(
        method: String,
        path: String,
        body: [String: Any]? = nil,
        bearer: String? = nil,
        expected: Int
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
            throw CommunityError.service("Bad community URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }
        if let bearer {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let url as URLError where url.code == .cancelled {
            throw CancellationError()
        } catch {
            throw CommunityError.offline
        }
        guard let http = response as? HTTPURLResponse else {
            throw CommunityError.service("The show’s server returned an unexpected response.")
        }
        if http.statusCode == expected { return data }
        throw Self.error(from: http, data: data)
    }

    private static func error(from http: HTTPURLResponse, data: Data) -> CommunityError {
        let body = try? JSONDecoder().decode(CommunityAPIErrorBody.self, from: data)
        let header = http.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
        return CommunityHTTPErrorMapper.communityError(status: http.statusCode, body: body, retryAfterHeader: header)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CommunityError.service("The show’s server returned data this app couldn’t read.")
        }
    }

    private func encodePath(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// Turns `{option: count}` into synthetic per-vote rows so `PollResults.tally` still works.
    static func expandVotes(pollId: String, counts: [String: Int]) -> [String: String] {
        var votes: [String: String] = [:]
        for (option, count) in counts where count > 0 {
            for index in 0..<count {
                votes["http-\(pollId)-\(option)-\(index)"] = option
            }
        }
        return votes
    }

    /// Histogram index 0 = 1 half-star … index 9 = 10 half-stars.
    static func expandRatings(movieId: String, histogram: [Int]) -> [String: Int] {
        var ratings: [String: Int] = [:]
        for (offset, count) in histogram.enumerated() where count > 0 {
            let half = offset + 1
            guard HalfStars.range.contains(half) else { continue }
            for index in 0..<count {
                ratings["http-\(movieId)-\(half)-\(index)"] = half
            }
        }
        return ratings
    }
}

private struct PollTallyDTO: Decodable {
    var pollId: String
    var counts: [String: Int]
    var total: Int
}

private struct MovieRatingsDTO: Decodable {
    var movieId: String?
    var count: Int
    var averageHalfStars: Double?
    var histogram: [Int]
}

private struct RatingsSummaryDTO: Decodable {
    var movies: [String: MovieRatingsDTO]
}
