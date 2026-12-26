import XCTest
import MRTCore
@testable import MovieRouletteTuesdayTV

/// Phase A Cloudflare community client. Every request goes through a stub
/// `URLProtocol`; nothing in this file talks to the live Worker.
final class TVCommunityClientTests: XCTestCase {
    private var identity: InstallIdentityStore!
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        identity = InstallIdentityStore(
            service: "com.movieroulettetuesday.app.tv.community.tests.\(UUID().uuidString)",
            account: "install-secret"
        )
        try? identity.deleteSecret()
        MockCommunityURLProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockCommunityURLProtocol.self]
        session = URLSession(configuration: config)
    }

    override func tearDown() {
        try? identity.deleteSecret()
        MockCommunityURLProtocol.reset()
        session.invalidateAndCancel()
        super.tearDown()
    }

    private func makeStore() -> HTTPCommunityStore {
        HTTPCommunityStore(
            baseURL: URL(string: "https://community.test")!,
            session: session,
            identity: identity
        )
    }

    // MARK: Keychain

    func testGeneratedSecretIs32BytesHex() throws {
        let secret = try InstallIdentityStore.generateSecret()
        XCTAssertEqual(secret.count, 64)
        XCTAssertTrue(InstallIdentityStore.isValidSecret(secret))
        XCTAssertEqual(InstallIdentityStore.installHash(for: secret).count, 64)
        XCTAssertTrue(CommunityContract.isValidInstallHash(InstallIdentityStore.installHash(for: secret)))
    }

    func testKeychainStoresThisDeviceOnlyNonSyncingSecret() throws {
        let secret = try identity.loadOrCreateSecret()
        XCTAssertEqual(try identity.loadSecret(), secret)
        let attrs = try XCTUnwrap(identity.storedAttributes())
        XCTAssertEqual(attrs[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        let sync = attrs[kSecAttrSynchronizable as String]
        if let flag = sync as? Bool {
            XCTAssertFalse(flag)
        } else if let number = sync as? NSNumber {
            XCTAssertFalse(number.boolValue)
        } else {
            XCTFail("synchronizable attribute missing: \(String(describing: sync))")
        }
        XCTAssertEqual(InstallIdentityStore.addAttributes[kSecAttrAccessible as String] as? String,
                       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(InstallIdentityStore.addAttributes[kSecAttrSynchronizable as String] as? Bool
                        ?? (InstallIdentityStore.addAttributes[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue,
                       false)
    }

    func testKeychainDeleteClearsSecret() throws {
        _ = try identity.loadOrCreateSecret()
        try identity.deleteSecret()
        XCTAssertNil(try identity.loadSecret())
        XCTAssertNil(try identity.storedAttributes())
    }

    // MARK: Register + Bearer

    func testRegisterPostsSHA256OfSecret() async throws {
        MockCommunityURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/v1/register")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            let body = try XCTUnwrap(Self.json(request))
            let hash = try XCTUnwrap(body["installHash"] as? String)
            XCTAssertTrue(CommunityContract.isValidInstallHash(hash))
            XCTAssertEqual(hash, hash.lowercased())
            return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
        }
        let store = makeStore()
        let status = await store.accountStatus()
        XCTAssertEqual(status, .available)
        let secret = try XCTUnwrap(identity.loadSecret())
        let recorded = try XCTUnwrap(MockCommunityURLProtocol.requests.first)
        let hash = try XCTUnwrap(Self.json(recorded)?["installHash"] as? String)
        XCTAssertEqual(hash, InstallIdentityStore.installHash(for: secret))
        XCTAssertEqual(MockCommunityURLProtocol.requests.count, 1)
    }

    func testWritesSendBearerSecretAfterRegister() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/v1/polls/Buzzsprout-19913482.good-bad/vote")
            let secret = try XCTUnwrap(self.identity.loadSecret())
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secret)")
            XCTAssertEqual(Self.json(request)?["option"] as? String, "good")
            return Self.jsonResponse(url: request.url!, status: 200, body: [
                "pollId": "Buzzsprout-19913482.good-bad",
                "counts": ["good": 1],
                "total": 1,
                "option": "good",
            ])
        }
        let store = makeStore()
        let name = try await store.submitVote(pollId: "Buzzsprout-19913482.good-bad", option: "good")
        XCTAssertEqual(name, "")
        XCTAssertEqual(MockCommunityURLProtocol.requests.map(\.httpMethod), ["POST", "PUT"])
    }

    func testMissingBearerIsNotUsedOnPublicReads() async throws {
        MockCommunityURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            return Self.jsonResponse(url: request.url!, status: 200, body: [
                "pollId": "Buzzsprout-19913482.good-bad",
                "counts": ["good": 2, "bad": 1],
                "total": 3,
            ])
        }
        let votes = try await makeStore().fetchVotes(pollId: "Buzzsprout-19913482.good-bad")
        XCTAssertEqual(votes.values.filter { $0 == "good" }.count, 2)
        XCTAssertEqual(votes.values.filter { $0 == "bad" }.count, 1)
    }

    // MARK: Ratings, polls, suggestions

    func testSubmitRatingPutsHalfStars() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/v1/movies/the-thing-1982/rating")
            XCTAssertEqual((Self.json(request)?["halfStars"] as? NSNumber)?.intValue, 7)
            XCTAssertNotNil(request.value(forHTTPHeaderField: "Authorization"))
            return Self.jsonResponse(url: request.url!, status: 200, body: [
                "movieId": "the-thing-1982",
                "count": 1,
                "averageHalfStars": 7,
                "histogram": [0, 0, 0, 0, 0, 0, 1, 0, 0, 0],
                "halfStars": 7,
            ])
        }
        _ = try await makeStore().submitRating(movieId: "the-thing-1982", halfStars: 7)
    }

    func testFetchRatingsExpandsTenBucketHistogram() async throws {
        MockCommunityURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/movies/the-thing-1982/ratings")
            return Self.jsonResponse(url: request.url!, status: 200, body: [
                "movieId": "the-thing-1982",
                "count": 3,
                "averageHalfStars": 6,
                "histogram": [1, 0, 0, 0, 0, 1, 0, 0, 0, 1],
            ])
        }
        let ratings = try await makeStore().fetchRatings(movieId: "the-thing-1982")
        XCTAssertEqual(ratings.values.sorted(), [1, 6, 10])
        let aggregate = RatingAggregate.from(halfStars: ratings.values)
        XCTAssertEqual(aggregate.count, 3)
        XCTAssertEqual(aggregate.average!, 17.0 / 6.0, accuracy: 1e-12)
    }

    func testRatingsSummaryFiltersRequestedMovies() async throws {
        MockCommunityURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/ratings/summary")
            return Self.jsonResponse(url: request.url!, status: 200, body: [
                "movies": [
                    "the-thing-1982": [
                        "count": 1,
                        "averageHalfStars": 9,
                        "histogram": [0, 0, 0, 0, 0, 0, 0, 0, 1, 0],
                    ],
                    "jaws-1975": [
                        "count": 1,
                        "averageHalfStars": 8,
                        "histogram": [0, 0, 0, 0, 0, 0, 0, 1, 0, 0],
                    ],
                ],
            ])
        }
        let all = try await makeStore().fetchAllRatings(movieIds: ["the-thing-1982"])
        XCTAssertEqual(Set(all.values.map(\.movieId)), ["the-thing-1982"])
        XCTAssertEqual(all.values.map(\.halfStars), [9])
    }

    func testDeleteRatingSendsBearerDelete() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.httpMethod, "DELETE")
            XCTAssertEqual(request.url?.path, "/v1/movies/the-thing-1982/rating")
            XCTAssertNotNil(request.value(forHTTPHeaderField: "Authorization"))
            return Self.jsonResponse(url: request.url!, status: 200, body: [
                "movieId": "the-thing-1982",
                "count": 0,
                "averageHalfStars": NSNull(),
                "histogram": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                "deleted": true,
            ])
        }
        _ = try await makeStore().deleteRating(movieId: "the-thing-1982")
    }

    func testSubmitSuggestionPostsContractFields() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/v1/suggestions")
            let body = try XCTUnwrap(Self.json(request))
            XCTAssertEqual(body["title"] as? String, "Tremors")
            XCTAssertEqual(body["category"] as? String, "Creature Feature")
            XCTAssertEqual(body["note"] as? String, "Perfect 90s pacing")
            XCTAssertEqual(body["creditName"] as? String, "Burt")
            XCTAssertEqual(body["appVersion"] as? String, "1.4 (1)")
            XCTAssertNotNil(request.value(forHTTPHeaderField: "Authorization"))
            return Self.jsonResponse(url: request.url!, status: 201, body: [
                "id": "s1", "kind": "suggestion", "created": 1,
            ])
        }
        try await makeStore().submitSuggestion(
            InAppSuggestion(title: "Tremors", category: "Creature Feature", note: "Perfect 90s pacing", creditName: "Burt"),
            appVersion: "1.4 (1)"
        )
    }

    // MARK: Errors

    func testRateLimitedResponseSurfacesRetryAfter() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            return Self.jsonResponse(
                url: request.url!,
                status: 429,
                body: ["error": "rate_limited", "message": "Slow down.", "retryAfter": 42],
                headers: ["Retry-After": "42"]
            )
        }
        do {
            try await makeStore().submitSuggestion(InAppSuggestion(title: "Repo Man"), appVersion: "1.4 (1)")
            XCTFail("expected busy")
        } catch {
            XCTAssertEqual(error as? CommunityError, .busy(retryAfter: 42))
            XCTAssertEqual((error as? CommunityError)?.backoffSeconds, 42)
        }
    }

    func testDeleteMeClearsKeychainSecret() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.httpMethod, "DELETE")
            XCTAssertEqual(request.url?.path, "/v1/me")
            XCTAssertNotNil(request.value(forHTTPHeaderField: "Authorization"))
            return Self.jsonResponse(url: request.url!, status: 200, body: [
                "deleted": true,
                "removed": ["votes": 2, "ratings": 1, "inbox": 1],
            ])
        }
        let store = makeStore()
        _ = await store.accountStatus()
        XCTAssertNotNil(try identity.loadSecret())
        try await store.deleteMyCommunityData()
        XCTAssertNil(try identity.loadSecret())
        XCTAssertTrue(MockCommunityURLProtocol.requests.contains { $0.httpMethod == "DELETE" && $0.url?.path == "/v1/me" })
    }

    func testUnauthorizedMapsToNotSignedIn() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            return Self.jsonResponse(url: request.url!, status: 401, body: [
                "error": "unauthorized", "message": "Install is not registered.",
            ])
        }
        do {
            _ = try await makeStore().submitVote(pollId: "Buzzsprout-19913482.good-bad", option: "good")
            XCTFail("expected unauthorized")
        } catch {
            XCTAssertEqual(error as? CommunityError, .notSignedIn)
        }
    }

    // MARK: Contract vectors (origin/main backend/contract/vectors.json)

    func testRegisterInstallHashVectors() {
        XCTAssertTrue(CommunityContract.isValidInstallHash(String(repeating: "a", count: 64)))
        XCTAssertFalse(CommunityContract.isValidInstallHash(String(repeating: "A", count: 64)), "uppercase hex installHash rejected")
        XCTAssertFalse(CommunityContract.isValidInstallHash("deadbeef"), "short installHash rejected")
        XCTAssertFalse(CommunityContract.isValidInstallHash(""), "missing installHash rejected")
    }

    func testPollOptionVectors() {
        let accepted: [(String, String)] = [
            ("Buzzsprout-19913482.good-bad", "good"),
            ("Buzzsprout-19913482.good-bad", "bad"),
            ("Buzzsprout-19913482.recommend", "yes"),
            ("Buzzsprout-19913482.recommend", "no"),
            ("Buzzsprout-19913482.argument", "host-1"),
            ("Buzzsprout-19913482.argument", "host-3"),
            ("Buzzsprout-19913482.argument", "tie"),
            ("Buzzsprout-19913482.custom-1a2b3c4d", "opt-1"),
            ("Buzzsprout-19913482.custom-1a2b3c4d", "opt-12"),
        ]
        for (poll, option) in accepted {
            XCTAssertTrue(CommunityContract.isValidPollId(poll), poll)
            XCTAssertTrue(CommunityContract.isOptionAllowed(pollId: poll, option: option), "\(poll) \(option)")
        }
        let rejected: [(String, String)] = [
            ("Buzzsprout-19913482.good-bad", "yes"),
            ("Buzzsprout-19913482.recommend", "good"),
            ("Buzzsprout-19913482.argument", "host-0"),
            ("Buzzsprout-19913482.argument", "host-100"),
            ("Buzzsprout-19913482.custom-1a2b3c4d", "opt-0"),
            ("Buzzsprout-19913482.custom-1a2b3c4d", "good"),
        ]
        for (poll, option) in rejected {
            XCTAssertFalse(CommunityContract.isOptionAllowed(pollId: poll, option: option), "\(poll) \(option)")
        }
        XCTAssertFalse(CommunityContract.isValidPollId("bad poll id!"))
    }

    func testHalfStarRatingVectors() {
        XCTAssertTrue(CommunityContract.isValidHalfStars(1))
        XCTAssertTrue(CommunityContract.isValidHalfStars(7))
        XCTAssertTrue(CommunityContract.isValidHalfStars(10))
        XCTAssertFalse(CommunityContract.isValidHalfStars(0))
        XCTAssertFalse(CommunityContract.isValidHalfStars(11))
        XCTAssertFalse(CommunityContract.isValidHalfStars(-1))
    }

    func testSuggestionBoundVectors() {
        XCTAssertNil(CommunityContract.validateSuggestion(
            title: String(repeating: "T", count: 120),
            category: String(repeating: "C", count: 120),
            note: String(repeating: "N", count: 280),
            creditName: String(repeating: "A", count: 60),
            appVersion: "1.4 (1)"
        ))
        XCTAssertNotNil(CommunityContract.validateSuggestion(title: "   \n\t  ", category: nil, note: "", creditName: "", appVersion: ""))
        XCTAssertNotNil(CommunityContract.validateSuggestion(title: String(repeating: "T", count: 121), category: nil, note: "", creditName: "", appVersion: ""))
        XCTAssertNotNil(CommunityContract.validateSuggestion(title: "Jaws", category: nil, note: String(repeating: "N", count: 281), creditName: "", appVersion: ""))
        XCTAssertNotNil(CommunityContract.validateSuggestion(title: "Jaws", category: nil, note: "", creditName: String(repeating: "A", count: 61), appVersion: ""))
        XCTAssertNotNil(CommunityContract.validateSuggestion(title: "Jaws", category: String(repeating: "C", count: 121), note: "", creditName: "", appVersion: ""))
        XCTAssertNotNil(CommunityContract.validateSuggestion(title: "Jaws", category: nil, note: "", creditName: "", appVersion: String(repeating: "V", count: 41)))
    }

    func testClientRejectsOutOfRangeRatingWithoutNetworking() async {
        MockCommunityURLProtocol.handler = { _ in
            XCTFail("must not hit the network for invalid halfStars")
            throw URLError(.badURL)
        }
        do {
            _ = try await makeStore().submitRating(movieId: "the-thing-1982", halfStars: 0)
            XCTFail("expected invalidStars")
        } catch {
            XCTAssertEqual(error as? CommunityError, .invalidStars)
        }
        XCTAssertTrue(MockCommunityURLProtocol.requests.isEmpty)
    }

    func testClientRejectsIllegalPollOptionWithoutNetworking() async {
        MockCommunityURLProtocol.handler = { _ in
            XCTFail("must not hit the network for invalid option")
            throw URLError(.badURL)
        }
        do {
            _ = try await makeStore().submitVote(pollId: "Buzzsprout-19913482.good-bad", option: "yes")
            XCTFail("expected invalidOption")
        } catch {
            XCTAssertEqual(error as? CommunityError, .invalidOption)
        }
        XCTAssertTrue(MockCommunityURLProtocol.requests.isEmpty)
    }

    func testTVPrivacyCopyNamesTheShowServer() {
        XCTAssertEqual(
            CommunityError.busy(retryAfter: 5).localizedDescription,
            "The show’s server is busy right now. Try again in 5 seconds."
        )
        XCTAssertFalse(CommunityError.notSignedIn.localizedDescription.localizedCaseInsensitiveContains("icloud"))
    }

    // MARK: Helpers

    private static func json(_ request: URLRequest) -> [String: Any]? {
        guard let data = bodyData(request) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func bodyData(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: 1024)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    private static func jsonResponse(
        url: URL,
        status: Int,
        body: [String: Any],
        headers: [String: String] = [:]
    ) -> (HTTPURLResponse, Data) {
        let data = try! JSONSerialization.data(withJSONObject: body, options: [])
        var all = headers
        all["Content-Type"] = "application/json"
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: all)!
        return (response, data)
    }
}

/// Intercepts every request on the injected session. Unstubbed calls fail closed.
final class MockCommunityURLProtocol: URLProtocol, @unchecked Sendable {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static var requests: [URLRequest] = []
    private static let lock = NSLock()

    static func reset() {
        lock.lock()
        handler = nil
        requests = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let handler = Self.handler
        Self.lock.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
