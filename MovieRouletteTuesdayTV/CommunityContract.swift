import Foundation
import MRTCore

/// Client-side checks that match `backend/contract/openapi.yaml` and
/// `backend/contract/vectors.json` (Phase A). The Worker still validates;
/// these keep obviously illegal requests off the network.
enum CommunityContract {
    static let installHashPattern = "^[0-9a-f]{64}$"
    static let pollIdPattern = "^[A-Za-z0-9._-]{1,200}$"
    static let movieIdMaxLength = 200
    static let titleLimit = 120
    static let categoryLimit = 120
    static let noteLimit = 280
    static let creditNameLimit = 60
    static let appVersionLimit = 40
    static let mailMessageLimit = 2_000
    static let mailSubjectLimit = 120
    static let bearerMin = 32
    static let bearerMax = 128

    static func isValidInstallHash(_ value: String) -> Bool {
        value.range(of: installHashPattern, options: .regularExpression) != nil
    }

    static func isValidBearerSecret(_ secret: String) -> Bool {
        let length = secret.count
        guard length >= bearerMin, length <= bearerMax else { return false }
        if secret.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { return false }
        if secret.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) { return false }
        return true
    }

    static func isValidPollId(_ pollId: String) -> Bool {
        pollId.range(of: pollIdPattern, options: .regularExpression) != nil
    }

    static func isValidMovieId(_ movieId: String) -> Bool {
        guard !movieId.isEmpty, movieId.count <= movieIdMaxLength else { return false }
        return !movieId.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f }
    }

    /// Mirrors Worker `isOptionAllowed` / PollFactory option ids.
    static func isOptionAllowed(pollId: String, option: String) -> Bool {
        if pollId.hasSuffix(".good-bad") { return option == "good" || option == "bad" }
        if pollId.hasSuffix(".recommend") { return option == "yes" || option == "no" }
        if pollId.hasSuffix(".argument") {
            return option == "tie" || option.range(of: "^host-[1-9][0-9]?$", options: .regularExpression) != nil
        }
        return option.range(of: "^opt-[1-9][0-9]?$", options: .regularExpression) != nil
    }

    static func isValidHalfStars(_ value: Int) -> Bool {
        HalfStars.range.contains(value)
    }

    static func validateSuggestion(
        title: String,
        category: String?,
        note: String,
        creditName: String,
        appVersion: String
    ) -> String? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty || trimmedTitle.count > titleLimit {
            return "title must be 1..120 characters."
        }
        if note.trimmingCharacters(in: .whitespacesAndNewlines).count > noteLimit {
            return "note must be at most 280 characters."
        }
        if creditName.trimmingCharacters(in: .whitespacesAndNewlines).count > creditNameLimit {
            return "creditName must be at most 60 characters."
        }
        if let category, category.trimmingCharacters(in: .whitespacesAndNewlines).count > categoryLimit {
            return "category must be at most 120 characters."
        }
        if appVersion.trimmingCharacters(in: .whitespacesAndNewlines).count > appVersionLimit {
            return "appVersion must be at most 40 characters."
        }
        return nil
    }

    static func validateMail(
        message: String,
        subject: String,
        creditName: String,
        appVersion: String
    ) -> String? {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedMessage.isEmpty || trimmedMessage.count > mailMessageLimit {
            return "message must be 1..2000 characters."
        }
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).count > mailSubjectLimit {
            return "subject must be at most 120 characters."
        }
        if creditName.trimmingCharacters(in: .whitespacesAndNewlines).count > creditNameLimit {
            return "creditName must be at most 60 characters."
        }
        if appVersion.trimmingCharacters(in: .whitespacesAndNewlines).count > appVersionLimit {
            return "appVersion must be at most 40 characters."
        }
        return nil
    }
}

/// JSON error body: `{"error": code, "message": string, "retryAfter"?: number}`.
struct CommunityAPIErrorBody: Decodable, Equatable, Sendable {
    var error: String
    var message: String
    var retryAfter: Int?
}

enum CommunityHTTPErrorMapper {
    static func communityError(status: Int, body: CommunityAPIErrorBody?, retryAfterHeader: Int?) -> CommunityError {
        let retry = body?.retryAfter ?? retryAfterHeader
        let code = body?.error ?? ""
        switch (status, code) {
        case (429, _), (_, "rate_limited"):
            return .busy(retryAfter: retry)
        case (_, "invalid_option"):
            return .invalidOption
        case (_, "invalid_stars"):
            return .invalidStars
        case (401, _), (_, "unauthorized"):
            return .notSignedIn
        case (404, _), (_, "not_found"):
            return .notSetUp
        default:
            if let message = body?.message, !message.isEmpty {
                return .service(message)
            }
            return .service("The show’s server couldn’t complete that. Try again later.")
        }
    }
}
