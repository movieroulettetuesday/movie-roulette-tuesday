import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

final class ListenerMailTests: XCTestCase {
    func testValidationLimits() {
        XCTAssertEqual(ListenerMail(message: "   ").problems, [.missingMessage])
        XCTAssertTrue(ListenerMail(message: " Hello hosts ").isValid)
        XCTAssertTrue(ListenerMail(message: String(repeating: "m", count: 2_000)).isValid)
        XCTAssertEqual(ListenerMail(message: String(repeating: "m", count: 2_001)).problems, [.messageTooLong])
        XCTAssertTrue(ListenerMail(message: "Hi", subject: String(repeating: "s", count: 120)).isValid)
        XCTAssertEqual(
            ListenerMail(message: "Hi", subject: String(repeating: "s", count: 121)).problems,
            [.subjectTooLong]
        )
        XCTAssertTrue(ListenerMail(message: "Hi", creditName: String(repeating: "n", count: 60)).isValid)
        XCTAssertEqual(
            ListenerMail(message: "Hi", creditName: String(repeating: "n", count: 61)).problems,
            [.nameTooLong]
        )
        XCTAssertEqual(ListenerMail(message: "Hi").messageCount, 2)
        XCTAssertEqual(ListenerMail(message: String(repeating: "m", count: 1_800)).isApproachingMessageLimit, true)
        XCTAssertEqual(ListenerMail(message: String(repeating: "m", count: 2_001)).isOverMessageLimit, true)
    }

    func testRateLimitCopyUsesRetryAfter() {
        XCTAssertEqual(ListenerMail.rateLimitMessage(retryAfter: 600), "You just sent mail. Try again in 10 min.")
        XCTAssertEqual(ListenerMail.rateLimitMessage(retryAfter: 1), "You just sent mail. Try again in 1 second.")
        XCTAssertEqual(ListenerMail.rateLimitMessage(retryAfter: 12), "You just sent mail. Try again in 12 seconds.")
        XCTAssertEqual(ListenerMail.rateLimitMessage(retryAfter: nil), "You just sent mail. Try again in a moment.")
    }

    func testPrivacyCopyHasNoICloudWording() {
        XCTAssertFalse(AppSettings.privacyNote.localizedCaseInsensitiveContains("icloud"))
        XCTAssertTrue(AppSettings.privacyNote.contains("listener mail"))
        XCTAssertTrue(AppSettings.privacyNote.contains("show’s server") || AppSettings.privacyNote.contains("show's server"))
    }
}

@MainActor
final class ListenerMailServiceTests: XCTestCase {
    func testSubmitMailSurfacesRateLimitWait() async throws {
        let store = RateLimitedMailStore()
        let suite = "mrt-mail-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = CommunityService(store: store, defaults: defaults)
        let error = await service.submitMail(ListenerMail(message: "Hello hosts"))
        XCTAssertEqual(error, "You just sent mail. Try again in 10 min.")
    }

    func testSubmitMailRejectsInvalidDraftWithoutCallingTheStore() async throws {
        let store = RateLimitedMailStore()
        let suite = "mrt-mail-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = CommunityService(store: store, defaults: defaults)
        let error = await service.submitMail(ListenerMail(message: "  "))
        XCTAssertEqual(error, "Write a message.")
        let calls = await store.calls
        XCTAssertEqual(calls, 0)
    }
}

private actor RateLimitedMailStore: CommunityStore {
    private(set) var calls = 0

    func accountStatus() async -> CommunityAccountStatus { .available }
    func submitVote(pollId: String, option: String) async throws -> String { throw CommunityError.notSetUp }
    func fetchVotes(pollId: String) async throws -> [String: String] { [:] }
    func myVote(pollId: String) async throws -> String? { nil }
    func submitRating(movieId: String, halfStars: Int) async throws -> String { throw CommunityError.notSetUp }
    func fetchRatings(movieId: String) async throws -> [String: Int] { [:] }
    func fetchAllRatings(movieIds: [String]) async throws -> [String: ListenerRatingEntry] { [:] }
    func myRating(movieId: String) async throws -> Int? { nil }
    func submitSuggestion(_ suggestion: InAppSuggestion, appVersion: String) async throws { throw CommunityError.notSetUp }
    func submitMail(_ mail: ListenerMail, appVersion: String) async throws {
        calls += 1
        throw CommunityError.busy(retryAfter: 600)
    }
}
