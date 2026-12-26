import Security
import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

// MARK: - Mock server (never hits the live workers.dev host)

private struct RecordedRequest: Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data
}

private final class MockCommunityServer: @unchecked Sendable {
    static let shared = MockCommunityServer()

    struct Scripted: Sendable {
        var status: Int
        var body: Data
        var headers: [String: String]
    }

    private let lock = NSLock()
    private var recorded: [String: [RecordedRequest]] = [:]
    private var queues: [String: [Scripted]] = [:]
    private var fallback: [String: @Sendable (RecordedRequest) -> Scripted] = [:]

    func reset(host: String) {
        lock.lock(); defer { lock.unlock() }
        recorded[host] = []
        queues[host] = []
        fallback[host] = nil
    }

    func enqueue(host: String, status: Int, json: Any, headers: [String: String] = [:]) {
        let data: Data
        if JSONSerialization.isValidJSONObject(json) {
            data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        } else if let s = json as? String {
            data = Data(s.utf8)
        } else {
            data = Data()
        }
        lock.lock(); defer { lock.unlock() }
        queues[host, default: []].append(Scripted(status: status, body: data, headers: headers))
    }

    func setFallback(host: String, handler: @escaping @Sendable (RecordedRequest) -> Scripted) {
        lock.lock(); defer { lock.unlock() }
        fallback[host] = handler
    }

    func requests(host: String) -> [RecordedRequest] {
        lock.lock(); defer { lock.unlock() }
        return recorded[host] ?? []
    }

    func respond(host: String, request: RecordedRequest) -> Scripted {
        lock.lock(); defer { lock.unlock() }
        recorded[host, default: []].append(request)
        if var queue = queues[host], !queue.isEmpty {
            let next = queue.removeFirst()
            queues[host] = queue
            return next
        }
        if let fallback = fallback[host] {
            return fallback(request)
        }
        return Scripted(status: 500, body: Data(#"{"error":"internal_error","message":"unscripted"}"#.utf8), headers: [:])
    }
}

private final class MockCommunityURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasSuffix(".community.test") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let recorded = RecordedRequest(
            method: request.httpMethod ?? "GET",
            path: url.path,
            headers: request.allHTTPHeaderFields ?? [:],
            body: Self.body(of: request)
        )
        let scripted = MockCommunityServer.shared.respond(host: host, request: recorded)
        let response = HTTPURLResponse(
            url: url, statusCode: scripted.status, httpVersion: "HTTP/1.1", headerFields: scripted.headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: scripted.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: size)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

private struct Harness {
    let host: String
    let store: CloudflareCommunityStore
    let secrets: MemoryInstallSecretStore
    let defaults: UserDefaults
    let suite: String

    static func make(secret: String? = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa") throws -> Harness {
        let host = "mock-\(UUID().uuidString.lowercased()).community.test"
        MockCommunityServer.shared.reset(host: host)
        let suite = "mrt-cf-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let secrets = MemoryInstallSecretStore(secret: secret)
        let session = CloudflareCommunityStore.makeSession(protocolClasses: [MockCommunityURLProtocol.self])
        let store = CloudflareCommunityStore(
            baseURL: URL(string: "https://\(host)")!,
            session: session,
            secrets: secrets,
            defaults: defaults
        )
        return Harness(host: host, store: store, secrets: secrets, defaults: defaults, suite: suite)
    }

    func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        MockCommunityServer.shared.reset(host: host)
    }

    var requests: [RecordedRequest] { MockCommunityServer.shared.requests(host: host) }

    func enqueue(_ status: Int, _ json: Any, headers: [String: String] = [:]) {
        MockCommunityServer.shared.enqueue(host: host, status: status, json: json, headers: headers)
    }
}

final class CloudflareCommunityStoreTests: XCTestCase {
    func testInstallSecretIs32BytesHexAndHashMatchesSHA256() throws {
        let secret = try CommunityInstallSecret.generate()
        XCTAssertEqual(secret.count, 64)
        XCTAssertTrue(secret.allSatisfy(\.isHexDigit))
        XCTAssertEqual(secret, secret.lowercased())
        XCTAssertTrue(CommunityInstallSecret.isValidBearerSecret(secret))
        XCTAssertEqual(CommunityInstallSecret.installHash(for: secret), SHA256Digest.hex(secret))
        XCTAssertEqual(
            CommunityInstallSecret.installHash(for: "abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        XCTAssertEqual(CommunityInstallSecret.installHash(for: secret).count, 64)
        XCTAssertEqual(CommunityInstallSecret.installHash(for: secret), CommunityInstallSecret.installHash(for: secret).lowercased())
    }

    func testKeychainItemIsThisDeviceOnlyAndNotSynchronizable() throws {
        let service = "mrt-cf-test-\(UUID().uuidString)"
        let store = KeychainInstallSecretStore(service: service, account: "install-secret")
        defer { try? store.deleteSecret() }
        let secret = try CommunityInstallSecret.generate()
        try store.saveSecret(secret)
        XCTAssertEqual(try store.loadSecret(), secret)
        let attrs = try XCTUnwrap(store.storedAttributes())
        XCTAssertEqual(attrs[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        let sync = attrs[kSecAttrSynchronizable as String]
        if let flag = sync as? Bool {
            XCTAssertFalse(flag)
        } else if let number = sync as? NSNumber {
            XCTAssertFalse(number.boolValue)
        } else {
            XCTAssertNil(sync, "synchronizable should be absent or false")
        }
        try store.deleteSecret()
        XCTAssertNil(try store.loadSecret())
    }

    func testRegisterPostsSHA256InstallHashAndStoresBearer() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(200, [
            "pollId": "Buzzsprout-19913482.good-bad",
            "counts": ["good": 1],
            "total": 1,
            "option": "good",
        ])
        let name = try await harness.store.submitVote(pollId: "Buzzsprout-19913482.good-bad", option: "good")
        XCTAssertEqual(name, CloudflareCommunityStore.voteRecordName(pollId: "Buzzsprout-19913482.good-bad"))
        let requests = harness.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].method, "POST")
        XCTAssertEqual(requests[0].path, "/v1/register")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: requests[0].body) as? [String: String])
        let secret = try XCTUnwrap(try harness.secrets.loadSecret())
        XCTAssertEqual(body["installHash"], SHA256Digest.hex(secret))
        XCTAssertEqual(body["installHash"]?.count, 64)
        XCTAssertEqual(requests[1].method, "PUT")
        XCTAssertEqual(requests[1].path, "/v1/polls/Buzzsprout-19913482.good-bad/vote")
        XCTAssertEqual(requests[1].headers["Authorization"], "Bearer \(secret)")
        let voteBody = try XCTUnwrap(JSONSerialization.jsonObject(with: requests[1].body) as? [String: String])
        XCTAssertEqual(voteBody["option"], "good")
    }

    func testUnauthorizedWriteReregistersOnceThenRetries() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(401, ["error": "unauthorized", "message": "Install is not registered."])
        harness.enqueue(201, ["registered": true])
        harness.enqueue(200, [
            "pollId": "p.good-bad", "counts": ["good": 1], "total": 1, "option": "good",
        ])
        _ = try await harness.store.submitVote(pollId: "p.good-bad", option: "good")
        let paths = harness.requests.map { "\($0.method) \($0.path)" }
        XCTAssertEqual(paths, [
            "POST /v1/register",
            "PUT /v1/polls/p.good-bad/vote",
            "POST /v1/register",
            "PUT /v1/polls/p.good-bad/vote",
        ])
    }

    func testUnauthorizedRetryDoesNotLoopForever() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(401, ["error": "unauthorized", "message": "no"])
        harness.enqueue(201, ["registered": true])
        harness.enqueue(401, ["error": "unauthorized", "message": "still no"])
        do {
            _ = try await harness.store.submitVote(pollId: "p.good-bad", option: "good")
            XCTFail("expected unauthorized")
        } catch {
            XCTAssertEqual(error as? CommunityError, .notSignedIn)
        }
        XCTAssertEqual(harness.requests.count, 4)
    }

    func testPollGetUsesETagAndIfNoneMatch() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(200, ["pollId": "p.good-bad", "counts": ["good": 2, "bad": 1], "total": 3], headers: ["ETag": "\"abc\""])
        harness.enqueue(304, "", headers: ["ETag": "\"abc\""])
        let first = try await harness.store.fetchVotes(pollId: "p.good-bad")
        XCTAssertEqual(first.values.sorted(), ["bad", "good", "good"])
        let second = try await harness.store.fetchVotes(pollId: "p.good-bad")
        XCTAssertEqual(second.values.sorted(), ["bad", "good", "good"])
        XCTAssertEqual(harness.requests[1].headers["If-None-Match"], "\"abc\"")
        XCTAssertNil(harness.requests[0].headers["Authorization"], "reads are anonymous")
    }

    func testDeleteVoteSendsBearerAndClearsLocalVote() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(200, ["pollId": "p.good-bad", "counts": ["good": 1], "total": 1, "option": "good"])
        harness.enqueue(200, ["pollId": "p.good-bad", "counts": [:], "total": 0, "deleted": true])
        _ = try await harness.store.submitVote(pollId: "p.good-bad", option: "good")
        try await harness.store.deleteVote(pollId: "p.good-bad")
        let mine = try await harness.store.myVote(pollId: "p.good-bad")
        XCTAssertNil(mine)
        XCTAssertEqual(harness.requests.last?.method, "DELETE")
        XCTAssertEqual(harness.requests.last?.path, "/v1/polls/p.good-bad/vote")
        XCTAssertTrue(harness.requests.last?.headers["Authorization"]?.hasPrefix("Bearer ") == true)
    }

    func testRatingUpsertDeleteGetAndSummary() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(200, [
            "movieId": "the-thing-1982", "count": 1, "averageHalfStars": 7, "histogram": [0, 0, 0, 0, 0, 0, 1, 0, 0, 0], "halfStars": 7,
        ])
        harness.enqueue(200, [
            "movieId": "the-thing-1982", "count": 1, "averageHalfStars": 7, "histogram": [0, 0, 0, 0, 0, 0, 1, 0, 0, 0],
        ])
        harness.enqueue(200, [
            "movies": [
                "the-thing-1982": ["count": 1, "averageHalfStars": 7, "histogram": [0, 0, 0, 0, 0, 0, 1, 0, 0, 0]],
            ],
        ])
        harness.enqueue(200, [
            "movieId": "the-thing-1982", "count": 0, "averageHalfStars": NSNull(), "histogram": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], "deleted": true,
        ])

        let name = try await harness.store.submitRating(movieId: "the-thing-1982", halfStars: 7)
        XCTAssertEqual(name, "rating-the-thing-1982")
        let put = harness.requests.first { $0.method == "PUT" }
        XCTAssertEqual(put?.path, "/v1/movies/the-thing-1982/rating")
        let putBody = try XCTUnwrap(JSONSerialization.jsonObject(with: put!.body) as? [String: Int])
        XCTAssertEqual(putBody["halfStars"], 7)

        let fetched = try await harness.store.fetchRatings(movieId: "the-thing-1982")
        XCTAssertEqual(Array(fetched.values), [7])
        let mine = try await harness.store.myRating(movieId: "the-thing-1982")
        XCTAssertEqual(mine, 7)

        let bulk = try await harness.store.fetchAllRatings(movieIds: ["the-thing-1982", "other"])
        XCTAssertEqual(bulk["rating-the-thing-1982"]?.halfStars, 7)
        XCTAssertNil(bulk["rating-other"])
        XCTAssertEqual(harness.requests.last?.path, "/v1/ratings/summary")

        let deleted = try await harness.store.deleteRating(movieId: "the-thing-1982")
        XCTAssertEqual(deleted, "rating-the-thing-1982")
        let gone = try await harness.store.myRating(movieId: "the-thing-1982")
        XCTAssertNil(gone)
        XCTAssertEqual(harness.requests.last?.method, "DELETE")
        XCTAssertEqual(harness.requests.last?.path, "/v1/movies/the-thing-1982/rating")
    }

    func testInvalidHalfStarsNeverHitsTheNetwork() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        do {
            _ = try await harness.store.submitRating(movieId: "m", halfStars: 0)
            XCTFail()
        } catch {
            XCTAssertEqual(error as? CommunityError, .invalidStars)
        }
        XCTAssertTrue(harness.requests.isEmpty)
    }

    func testSuggestionPostsContractFieldsAndMaps429RetryAfter() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(201, ["id": "s1", "kind": "suggestion", "created": 1])
        try await harness.store.submitSuggestion(
            InAppSuggestion(title: "Tremors", category: "Creature Feature", note: "Perfect 90s pacing", creditName: "Burt"),
            appVersion: "1.4 (1)"
        )
        let post = try XCTUnwrap(harness.requests.last)
        XCTAssertEqual(post.method, "POST")
        XCTAssertEqual(post.path, "/v1/suggestions")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: post.body) as? [String: String])
        XCTAssertEqual(body["title"], "Tremors")
        XCTAssertEqual(body["category"], "Creature Feature")
        XCTAssertEqual(body["note"], "Perfect 90s pacing")
        XCTAssertEqual(body["creditName"], "Burt")
        XCTAssertEqual(body["appVersion"], "1.4 (1)")

        harness.enqueue(429, ["error": "rate_limited", "message": "You just sent one. Try again in 10 min.", "retryAfter": 600])
        do {
            try await harness.store.submitSuggestion(InAppSuggestion(title: "Jaws"), appVersion: "1.4 (1)")
            XCTFail("expected rate limit")
        } catch {
            XCTAssertEqual(error as? CommunityError, .busy(retryAfter: 600))
        }
    }

    func testDeleteMeWipesSecretAndLocalVotes() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(200, ["pollId": "p.good-bad", "counts": ["good": 1], "total": 1, "option": "good"])
        harness.enqueue(200, ["deleted": true, "removed": ["votes": 1, "ratings": 0, "inbox": 0]])
        _ = try await harness.store.submitVote(pollId: "p.good-bad", option: "good")
        XCTAssertNotNil(try harness.secrets.loadSecret())
        try await harness.store.deleteMyData()
        XCTAssertNil(try harness.secrets.loadSecret())
        let mine = try await harness.store.myVote(pollId: "p.good-bad")
        XCTAssertNil(mine)
        XCTAssertEqual(harness.requests.last?.method, "DELETE")
        XCTAssertEqual(harness.requests.last?.path, "/v1/me")
    }

    func testNetworkFailureIsOfflineWithoutICloudWording() async throws {
        let host = "mock-\(UUID().uuidString.lowercased()).community.test"
        MockCommunityServer.shared.reset(host: host)
        defer { MockCommunityServer.shared.reset(host: host) }
        MockCommunityServer.shared.setFallback(host: host) { _ in
            MockCommunityServer.Scripted(status: 503, body: Data(), headers: [:])
        }
        let suite = "mrt-cf-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CloudflareCommunityStore(
            baseURL: URL(string: "https://\(host)")!,
            session: CloudflareCommunityStore.makeSession(protocolClasses: [MockCommunityURLProtocol.self]),
            secrets: MemoryInstallSecretStore(secret: String(repeating: "ab", count: 32)),
            defaults: defaults
        )
        do {
            _ = try await store.fetchVotes(pollId: "p.good-bad")
            XCTFail()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? ""
            XCTAssertFalse(message.localizedCaseInsensitiveContains("icloud"))
            XCTAssertEqual(message, "Couldn’t reach the show’s server. Try again later.")
        }
    }

    func testDefaultBaseURLIsTheLiveWorker() {
        XCTAssertEqual(
            CloudflareCommunityStore.defaultBaseURL.absoluteString,
            "https://mrt-community.themrtpodcast.workers.dev"
        )
    }

    func testMailPostsContractFieldsOmittingBlanks() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(201, ["id": "m1", "kind": "mail", "created": 1])
        try await harness.store.submitMail(
            ListenerMail(message: "  Love the Tremors episode.  ", subject: "  ", creditName: ""),
            appVersion: "1.4 (1)"
        )
        let post = try XCTUnwrap(harness.requests.last)
        XCTAssertEqual(post.method, "POST")
        XCTAssertEqual(post.path, "/v1/mail")
        XCTAssertEqual(post.headers["Authorization"], "Bearer \(try XCTUnwrap(try harness.secrets.loadSecret()))")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: post.body) as? [String: String])
        XCTAssertEqual(Set(body.keys), ["message", "appVersion"])
        XCTAssertEqual(body["message"], "Love the Tremors episode.")
        XCTAssertEqual(body["appVersion"], "1.4 (1)")
        XCTAssertNil(body["subject"])
        XCTAssertNil(body["creditName"])
    }

    func testMailPostsOptionalSubjectAndCreditName() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(201, ["id": "m2", "kind": "mail", "created": 2])
        try await harness.store.submitMail(
            ListenerMail(message: "Hello hosts", subject: "Mailbag", creditName: "Laura from Ohio"),
            appVersion: "  1.4 (1)  "
        )
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(harness.requests.last).body) as? [String: String])
        XCTAssertEqual(Set(body.keys), ["message", "subject", "creditName", "appVersion"])
        XCTAssertEqual(body["message"], "Hello hosts")
        XCTAssertEqual(body["subject"], "Mailbag")
        XCTAssertEqual(body["creditName"], "Laura from Ohio")
        XCTAssertEqual(body["appVersion"], "1.4 (1)")
    }

    func testMailOmitsBlankAppVersion() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(201, ["id": "m3", "kind": "mail", "created": 3])
        try await harness.store.submitMail(ListenerMail(message: "Hi"), appVersion: "   ")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(harness.requests.last).body) as? [String: String])
        XCTAssertEqual(Set(body.keys), ["message"])
    }

    func testMailRegistersOnFirstWriteThenSendsBearer() async throws {
        let harness = try Harness.make(secret: nil)
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(201, ["id": "m4", "kind": "mail", "created": 4])
        try await harness.store.submitMail(ListenerMail(message: "First write"), appVersion: "1.4 (1)")
        let requests = harness.requests
        XCTAssertEqual(requests.map { "\($0.method) \($0.path)" }, [
            "POST /v1/register",
            "POST /v1/mail",
        ])
        let secret = try XCTUnwrap(try harness.secrets.loadSecret())
        XCTAssertEqual(requests[1].headers["Authorization"], "Bearer \(secret)")
        let register = try XCTUnwrap(JSONSerialization.jsonObject(with: requests[0].body) as? [String: String])
        XCTAssertEqual(register["installHash"], SHA256Digest.hex(secret))
    }

    func testMailUnauthorizedWriteReregistersOnceThenRetries() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(401, ["error": "unauthorized", "message": "Install is not registered."])
        harness.enqueue(201, ["registered": true])
        harness.enqueue(201, ["id": "m5", "kind": "mail", "created": 5])
        try await harness.store.submitMail(ListenerMail(message: "Retry me"), appVersion: "1.4 (1)")
        XCTAssertEqual(harness.requests.map { "\($0.method) \($0.path)" }, [
            "POST /v1/register",
            "POST /v1/mail",
            "POST /v1/register",
            "POST /v1/mail",
        ])
    }

    func testMailUnauthorizedRetryDoesNotLoopForever() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(401, ["error": "unauthorized", "message": "no"])
        harness.enqueue(201, ["registered": true])
        harness.enqueue(401, ["error": "unauthorized", "message": "still no"])
        do {
            try await harness.store.submitMail(ListenerMail(message: "Nope"), appVersion: "1.4 (1)")
            XCTFail("expected unauthorized")
        } catch {
            XCTAssertEqual(error as? CommunityError, .notSignedIn)
        }
        XCTAssertEqual(harness.requests.count, 4)
    }

    func testMailMaps400ValidationError() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(400, ["error": "bad_request", "message": "message must be 1..2000 characters."])
        do {
            try await harness.store.submitMail(ListenerMail(message: "Hello"), appVersion: "1.4 (1)")
            XCTFail("expected validation error")
        } catch {
            XCTAssertEqual(error as? CommunityError, .service("message must be 1..2000 characters."))
        }
    }

    func testMailMaps429RetryAfter() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(429, ["error": "rate_limited", "message": "You just sent mail. Try again in 10 min.", "retryAfter": 600])
        do {
            try await harness.store.submitMail(ListenerMail(message: "Hello"), appVersion: "1.4 (1)")
            XCTFail("expected rate limit")
        } catch {
            XCTAssertEqual(error as? CommunityError, .busy(retryAfter: 600))
        }
        XCTAssertEqual(ListenerMail.rateLimitMessage(retryAfter: 600), "You just sent mail. Try again in 10 min.")
    }

    func testMailClientSideLengthValidationNeverHitsTheNetwork() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }

        let cases: [(ListenerMail, String)] = [
            (ListenerMail(message: "   "), "Write a message."),
            (ListenerMail(message: String(repeating: "m", count: 2_001)), "Messages can be up to 2000 characters."),
            (ListenerMail(message: "Hi", subject: String(repeating: "s", count: 121)), "Subjects can be up to 120 characters."),
            (ListenerMail(message: "Hi", creditName: String(repeating: "c", count: 61)), "Credit names can be up to 60 characters."),
        ]
        for (mail, message) in cases {
            do {
                try await harness.store.submitMail(mail, appVersion: "1.4 (1)")
                XCTFail("expected client-side rejection for \(message)")
            } catch {
                XCTAssertEqual(error as? CommunityError, .service(message))
            }
        }
        XCTAssertTrue(harness.requests.isEmpty)
    }

    func testMailNetworkFailureIsOfflineWithoutICloudWording() async throws {
        let host = "mock-\(UUID().uuidString.lowercased()).community.test"
        MockCommunityServer.shared.reset(host: host)
        defer { MockCommunityServer.shared.reset(host: host) }
        MockCommunityServer.shared.setFallback(host: host) { _ in
            MockCommunityServer.Scripted(status: 503, body: Data(), headers: [:])
        }
        let suite = "mrt-cf-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CloudflareCommunityStore(
            baseURL: URL(string: "https://\(host)")!,
            session: CloudflareCommunityStore.makeSession(protocolClasses: [MockCommunityURLProtocol.self]),
            secrets: MemoryInstallSecretStore(secret: String(repeating: "ab", count: 32)),
            defaults: defaults
        )
        do {
            try await store.submitMail(ListenerMail(message: "Hello"), appVersion: "1.4 (1)")
            XCTFail()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? ""
            XCTAssertFalse(message.localizedCaseInsensitiveContains("icloud"))
            XCTAssertEqual(message, "Couldn’t reach the show’s server. Try again later.")
        }
    }
}

final class CommunityContractVectorTests: XCTestCase {
    private struct Vectors: Decodable {
        var register: [RegisterVector]
        var pollOptions: [PollOptionVector]
        var ratings: [RatingVector]
        var suggestions: [SuggestionVector]
        var mail: [MailVector]
        var deleteMe: DeleteMeVector
    }

    private struct RegisterVector: Decodable {
        var name: String
        var body: [String: String]
        var expectedStatus: Int
        var expectedError: String?
    }

    private struct PollOptionVector: Decodable {
        var pollId: String
        var option: String
        var expectedStatus: Int
        var expectedError: String?
    }

    private struct RatingVector: Decodable {
        var movieId: String
        var halfStars: FlexibleNumber
        var expectedStatus: Int
        var expectedError: String?
    }

    private struct SuggestionVector: Decodable {
        var name: String
        var body: [String: String]
        var expectedStatus: Int
        var expectedError: String?
    }

    private struct MailVector: Decodable {
        var name: String
        var body: [String: String]
        var expectedStatus: Int
        var expectedError: String?
    }

    private struct DeleteMeVector: Decodable {
        var expectedRemoved: [String: Int]
        var postDeleteAuthStatus: Int
    }

    private enum FlexibleNumber: Decodable {
        case int(Int)
        case double(Double)
        case string(String)

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let i = try? c.decode(Int.self) { self = .int(i); return }
            if let d = try? c.decode(Double.self) { self = .double(d); return }
            self = .string(try c.decode(String.self))
        }

        var intValue: Int? {
            if case .int(let i) = self { return i }
            return nil
        }
    }

    private func loadVectors() throws -> Vectors {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("backend/contract/vectors.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Vectors.self, from: data)
    }

    func testRegisterVectorsMatchClientHashRules() throws {
        let vectors = try loadVectors()
        XCTAssertFalse(vectors.register.isEmpty)
        for vector in vectors.register {
            let hash = vector.body["installHash"]
            let valid = hash.map { $0.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil } ?? false
            if vector.expectedStatus == 201 {
                XCTAssertTrue(valid, vector.name)
                XCTAssertEqual(vector.expectedStatus, 201)
            } else {
                XCTAssertFalse(valid, vector.name)
                XCTAssertEqual(vector.expectedError, "bad_request")
            }
        }
        let generated = try CommunityInstallSecret.generate()
        XCTAssertNotNil(CommunityInstallSecret.installHash(for: generated).range(of: "^[0-9a-f]{64}$", options: .regularExpression))
    }

    func testPollOptionVectorsMatchPollFactoryIds() throws {
        let vectors = try loadVectors()
        for vector in vectors.pollOptions {
            let allowed = Self.optionAllowed(pollId: vector.pollId, option: vector.option)
            if vector.expectedStatus == 200 {
                XCTAssertTrue(allowed, "\(vector.pollId) \(vector.option)")
            } else if vector.expectedError == "invalid_option" {
                XCTAssertFalse(allowed, "\(vector.pollId) \(vector.option)")
            } else if vector.expectedError == "bad_request" {
                XCTAssertFalse(Self.validPollId(vector.pollId))
            }
        }
        let hosts = ["Rachael", "Karl", "Matt"]
        let goodBad = PollFactory.defaultPoll(forEpisode: "Buzzsprout-19913482", hosts: hosts)
        XCTAssertTrue(goodBad.id.hasSuffix(".good-bad") || goodBad.id.hasSuffix(".recommend") || goodBad.id.hasSuffix(".argument"))
        for option in goodBad.options {
            XCTAssertTrue(Self.optionAllowed(pollId: goodBad.id, option: option.id), option.id)
        }
    }

    func testRatingVectorsMatchHalfStarRange() throws {
        let vectors = try loadVectors()
        for vector in vectors.ratings {
            if vector.expectedStatus == 200 {
                let half = try XCTUnwrap(vector.halfStars.intValue)
                XCTAssertTrue(HalfStars.range.contains(half), "\(half)")
            } else {
                XCTAssertEqual(vector.expectedError, "invalid_stars")
                if let half = vector.halfStars.intValue {
                    XCTAssertFalse(HalfStars.range.contains(half))
                }
            }
        }
    }

    func testSuggestionVectorsMatchClientFieldLimits() throws {
        let vectors = try loadVectors()
        XCTAssertEqual(InAppSuggestion.titleLimit, 120)
        XCTAssertEqual(InAppSuggestion.noteLimit, 280)
        XCTAssertEqual(InAppSuggestion.nameLimit, 60)
        for vector in vectors.suggestions {
            let title = vector.body["title"] ?? ""
            let note = vector.body["note"] ?? ""
            let credit = vector.body["creditName"] ?? ""
            let category = vector.body["category"] ?? ""
            let version = vector.body["appVersion"] ?? ""
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let ok = !trimmedTitle.isEmpty
                && trimmedTitle.count <= InAppSuggestion.titleLimit
                && note.count <= InAppSuggestion.noteLimit
                && credit.count <= InAppSuggestion.nameLimit
                && category.count <= 120
                && version.count <= 40
            if vector.expectedStatus == 201 {
                XCTAssertTrue(ok, vector.name)
            } else {
                XCTAssertFalse(ok, vector.name)
                XCTAssertEqual(vector.expectedError, "bad_request")
            }
        }
    }

    func testMailVectorsMatchClientFieldLimits() throws {
        let vectors = try loadVectors()
        XCTAssertEqual(ListenerMail.messageLimit, 2_000)
        XCTAssertEqual(ListenerMail.subjectLimit, 120)
        XCTAssertEqual(ListenerMail.nameLimit, 60)
        XCTAssertFalse(vectors.mail.isEmpty)
        for vector in vectors.mail {
            let mail = ListenerMail(
                message: vector.body["message"] ?? "",
                subject: vector.body["subject"] ?? "",
                creditName: vector.body["creditName"] ?? ""
            )
            let version = (vector.body["appVersion"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let ok = mail.isValid && version.count <= ListenerMail.appVersionLimit
            if vector.expectedStatus == 201 {
                XCTAssertTrue(ok, vector.name)
            } else {
                XCTAssertFalse(ok, vector.name)
                XCTAssertEqual(vector.expectedError, "bad_request")
            }
        }
    }

    func testDeleteMeVectorShape() throws {
        let vectors = try loadVectors()
        XCTAssertEqual(vectors.deleteMe.expectedRemoved["votes"], 2)
        XCTAssertEqual(vectors.deleteMe.expectedRemoved["ratings"], 1)
        XCTAssertEqual(vectors.deleteMe.expectedRemoved["inbox"], 1)
        XCTAssertEqual(vectors.deleteMe.postDeleteAuthStatus, 401)
        let decoded = try JSONDecoder().decode(
            DeleteMeResponse.self,
            from: Data(#"{"deleted":true,"removed":{"votes":2,"ratings":1,"inbox":1}}"#.utf8)
        )
        XCTAssertTrue(decoded.deleted)
        XCTAssertEqual(decoded.removed.votes, 2)
    }

    func testAuthVectorsRequireBearerScheme() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("backend/contract/vectors.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let auth = try XCTUnwrap(json["auth"] as? [[String: Any]])
        XCTAssertEqual(auth.count, 3)
        for vector in auth {
            XCTAssertEqual(vector["expectedStatus"] as? Int, 401)
            XCTAssertEqual(vector["expectedError"] as? String, "unauthorized")
        }
    }

    private static func validPollId(_ pollId: String) -> Bool {
        pollId.range(of: "^[A-Za-z0-9._-]{1,200}$", options: .regularExpression) != nil
    }

    /// Mirrors `backend/src/validation.ts` `isOptionAllowed`.
    private static func optionAllowed(pollId: String, option: String) -> Bool {
        guard validPollId(pollId) else { return false }
        if pollId.hasSuffix(".good-bad") { return option == "good" || option == "bad" }
        if pollId.hasSuffix(".recommend") { return option == "yes" || option == "no" }
        if pollId.hasSuffix(".argument") {
            return option == "tie" || option.range(of: "^host-[1-9][0-9]?$", options: .regularExpression) != nil
        }
        return option.range(of: "^opt-[1-9][0-9]?$", options: .regularExpression) != nil
    }
}

@MainActor
final class CloudflareCommunityServiceDeleteTests: XCTestCase {
    func testDeleteMyCommunityDataClearsServiceState() async throws {
        let harness = try Harness.make()
        defer { harness.tearDown() }
        harness.enqueue(201, ["registered": true])
        harness.enqueue(200, ["pollId": "p.good-bad", "counts": ["good": 1], "total": 1, "option": "good"])
        harness.enqueue(200, ["pollId": "p.good-bad", "counts": ["good": 1], "total": 1])
        harness.enqueue(200, [
            "movieId": "m", "count": 1, "averageHalfStars": 8, "histogram": [0, 0, 0, 0, 0, 0, 0, 1, 0, 0], "halfStars": 8,
        ])
        harness.enqueue(200, [
            "movieId": "m", "count": 1, "averageHalfStars": 8, "histogram": [0, 0, 0, 0, 0, 0, 0, 1, 0, 0],
        ])
        harness.enqueue(200, ["deleted": true, "removed": ["votes": 1, "ratings": 1, "inbox": 0]])

        let suite = "mrt-cf-svc-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = CommunityService(store: harness.store, defaults: defaults)
        let poll = PollDefinition(
            id: "p.good-bad", episodeGuid: "e", question: "?",
            options: [PollOption(id: "good", label: "Good"), PollOption(id: "bad", label: "Bad")]
        )
        await service.vote(poll, option: poll.options[0])
        XCTAssertEqual(service.myVote(for: poll), "good")
        await service.submitListenerRating(movieId: "m", halfStars: 8)
        XCTAssertEqual(service.myListenerRating(movieId: "m"), 8)

        let error = await service.deleteMyCommunityData()
        XCTAssertNil(error)
        XCTAssertNil(service.myVote(for: poll))
        XCTAssertNil(service.myListenerRating(movieId: "m"))
        XCTAssertNil(try harness.secrets.loadSecret())
        XCTAssertFalse(AppSettings.privacyNote.localizedCaseInsensitiveContains("icloud"))
        XCTAssertTrue(AppSettings.privacyNote.contains("show’s server") || AppSettings.privacyNote.contains("show's server"))
    }
}
