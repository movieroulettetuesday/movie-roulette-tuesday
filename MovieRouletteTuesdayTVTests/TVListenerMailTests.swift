import XCTest
import MRTCore
@testable import MovieRouletteTuesdayTV

/// `POST /v1/mail` against a stub `URLProtocol`. Nothing here talks to the live Worker.
final class TVListenerMailTests: XCTestCase {
    private var identity: InstallIdentityStore!
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        identity = InstallIdentityStore(
            service: "com.movieroulettetuesday.app.tv.community.mail.tests.\(UUID().uuidString)",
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

    func testSubmitMailPostsContractFieldsAndOmitsBlanks() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/v1/mail")
            let body = try XCTUnwrap(Self.json(request))
            XCTAssertEqual(Set(body.keys), ["message", "appVersion"])
            XCTAssertEqual(body["message"] as? String, "Loved the Tremors episode.")
            XCTAssertEqual(body["appVersion"] as? String, "1.4 (1)")
            XCTAssertNil(body["subject"])
            XCTAssertNil(body["creditName"])
            XCTAssertNil(body["title"])
            let secret = try XCTUnwrap(self.identity.loadSecret())
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secret)")
            return Self.jsonResponse(url: request.url!, status: 201, body: [
                "id": "m1", "kind": "mail", "created": 1,
            ])
        }
        try await makeStore().submitMail(
            InAppListenerMail(subject: "  ", message: "  Loved the Tremors episode.  ", creditName: "\n"),
            appVersion: "1.4 (1)"
        )
        XCTAssertEqual(MockCommunityURLProtocol.requests.map(\.httpMethod), ["POST", "POST"])
        XCTAssertEqual(MockCommunityURLProtocol.requests.map { $0.url?.path }, ["/v1/register", "/v1/mail"])
    }

    func testSubmitMailIncludesOptionalSubjectAndCredit() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            let body = try XCTUnwrap(Self.json(request))
            XCTAssertEqual(Set(body.keys), ["message", "subject", "creditName", "appVersion"])
            XCTAssertEqual(body["message"] as? String, "Please cover more practical effects.")
            XCTAssertEqual(body["subject"] as? String, "Practical effects")
            XCTAssertEqual(body["creditName"] as? String, "Burt")
            XCTAssertEqual(body["appVersion"] as? String, "1.4 (1)")
            return Self.jsonResponse(url: request.url!, status: 201, body: [
                "id": "m2", "kind": "mail", "created": 2,
            ])
        }
        try await makeStore().submitMail(
            InAppListenerMail(
                subject: " Practical effects ",
                message: "Please cover more practical effects.",
                creditName: " Burt "
            ),
            appVersion: "1.4 (1)"
        )
    }

    func testSubmitMailRegistersThenSendsBearer() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.url?.path, "/v1/mail")
            let secret = try XCTUnwrap(self.identity.loadSecret())
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secret)")
            return Self.jsonResponse(url: request.url!, status: 201, body: [
                "id": "m3", "kind": "mail", "created": 3,
            ])
        }
        try await makeStore().submitMail(InAppListenerMail(message: "Hello from the couch."), appVersion: "1.4 (1)")
        XCTAssertEqual(MockCommunityURLProtocol.requests.count, 2)
    }

    func testSubmitMailReRegistersOnceOnUnauthorizedThenSucceeds() async throws {
        var mailAttempts = 0
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            XCTAssertEqual(request.url?.path, "/v1/mail")
            mailAttempts += 1
            if mailAttempts == 1 {
                return Self.jsonResponse(url: request.url!, status: 401, body: [
                    "error": "unauthorized", "message": "Install is not registered.",
                ])
            }
            return Self.jsonResponse(url: request.url!, status: 201, body: [
                "id": "m4", "kind": "mail", "created": 4,
            ])
        }
        try await makeStore().submitMail(InAppListenerMail(message: "Retry after register."), appVersion: "1.4 (1)")
        XCTAssertEqual(mailAttempts, 2)
        XCTAssertEqual(
            MockCommunityURLProtocol.requests.map { $0.url?.path },
            ["/v1/register", "/v1/mail", "/v1/register", "/v1/mail"]
        )
    }

    func testSubmitMailDoesNotRetryUnauthorizedMoreThanOnce() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            return Self.jsonResponse(url: request.url!, status: 401, body: [
                "error": "unauthorized", "message": "Install is not registered.",
            ])
        }
        do {
            try await makeStore().submitMail(InAppListenerMail(message: "Still unauthorized."), appVersion: "1.4 (1)")
            XCTFail("expected unauthorized")
        } catch {
            XCTAssertEqual(error as? CommunityError, .notSignedIn)
        }
        XCTAssertEqual(
            MockCommunityURLProtocol.requests.map { $0.url?.path },
            ["/v1/register", "/v1/mail", "/v1/register", "/v1/mail"]
        )
    }

    func testSubmitMailCreated201Succeeds() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            return Self.jsonResponse(url: request.url!, status: 201, body: [
                "id": "inbox-9", "kind": "mail", "created": 1_704_000_000_000,
            ])
        }
        try await makeStore().submitMail(InAppListenerMail(message: "Created."), appVersion: "1.4 (1)")
    }

    func testSubmitMailValidationErrorSurfacesServerMessage() async throws {
        MockCommunityURLProtocol.handler = { request in
            if request.url?.path == "/v1/register" {
                return Self.jsonResponse(url: request.url!, status: 201, body: ["registered": true])
            }
            return Self.jsonResponse(url: request.url!, status: 400, body: [
                "error": "bad_request", "message": "message must be 1..2000 characters.",
            ])
        }
        do {
            try await makeStore().submitMail(InAppListenerMail(message: "Hello"), appVersion: "1.4 (1)")
            XCTFail("expected bad_request")
        } catch {
            XCTAssertEqual(error as? CommunityError, .service("message must be 1..2000 characters."))
        }
    }

    func testSubmitMailRateLimitSurfacesRetryAfter() async throws {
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
            try await makeStore().submitMail(InAppListenerMail(message: "Too soon."), appVersion: "1.4 (1)")
            XCTFail("expected busy")
        } catch {
            XCTAssertEqual(error as? CommunityError, .busy(retryAfter: 42))
            XCTAssertEqual(
                (error as? CommunityError)?.localizedDescription,
                "The show’s server is busy right now. Try again in 42 seconds."
            )
        }
    }

    func testClientRejectsEmptyAndOverlongMailWithoutNetworking() async {
        MockCommunityURLProtocol.handler = { _ in
            XCTFail("must not hit the network for invalid mail")
            throw URLError(.badURL)
        }
        let store = makeStore()
        do {
            try await store.submitMail(InAppListenerMail(message: "   \n"), appVersion: "1.4 (1)")
            XCTFail("expected empty message rejection")
        } catch {
            XCTAssertEqual(error as? CommunityError, .service("message must be 1..2000 characters."))
        }
        do {
            try await store.submitMail(
                InAppListenerMail(message: String(repeating: "M", count: 2_001)),
                appVersion: "1.4 (1)"
            )
            XCTFail("expected overlong message rejection")
        } catch {
            XCTAssertEqual(error as? CommunityError, .service("message must be 1..2000 characters."))
        }
        do {
            try await store.submitMail(
                InAppListenerMail(subject: String(repeating: "S", count: 121), message: "Hello"),
                appVersion: "1.4 (1)"
            )
            XCTFail("expected overlong subject rejection")
        } catch {
            XCTAssertEqual(error as? CommunityError, .service("subject must be at most 120 characters."))
        }
        do {
            try await store.submitMail(
                InAppListenerMail(message: "Hello", creditName: String(repeating: "A", count: 61)),
                appVersion: "1.4 (1)"
            )
            XCTFail("expected overlong credit rejection")
        } catch {
            XCTAssertEqual(error as? CommunityError, .service("creditName must be at most 60 characters."))
        }
        XCTAssertTrue(MockCommunityURLProtocol.requests.isEmpty)
    }

    func testMailBoundVectors() {
        XCTAssertNil(CommunityContract.validateMail(
            message: String(repeating: "M", count: 2_000),
            subject: String(repeating: "S", count: 120),
            creditName: String(repeating: "A", count: 60),
            appVersion: "1.4 (1)"
        ))
        XCTAssertNotNil(CommunityContract.validateMail(message: "   ", subject: "", creditName: "", appVersion: ""))
        XCTAssertNotNil(CommunityContract.validateMail(
            message: String(repeating: "M", count: 2_001), subject: "", creditName: "", appVersion: ""
        ))
        XCTAssertNotNil(CommunityContract.validateMail(
            message: "Hello", subject: String(repeating: "S", count: 121), creditName: "", appVersion: ""
        ))
        XCTAssertNotNil(CommunityContract.validateMail(
            message: "Hello", subject: "", creditName: String(repeating: "A", count: 61), appVersion: ""
        ))
        XCTAssertTrue(InAppListenerMail(message: "Hello").isValid)
        XCTAssertFalse(InAppListenerMail(message: "  ").isValid)
        XCTAssertEqual(InAppListenerMail(message: "Hi").messageCharacterCount, 2)
    }

    func testMailPrivacyCopyNamesTheShowServer() {
        XCTAssertFalse(CommunityError.busy(retryAfter: 5).localizedDescription.localizedCaseInsensitiveContains("icloud"))
        XCTAssertTrue(
            CommunityError.busy(retryAfter: 42).localizedDescription.contains("42 seconds")
        )
    }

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
