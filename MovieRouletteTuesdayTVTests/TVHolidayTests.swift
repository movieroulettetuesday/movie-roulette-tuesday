import XCTest
@testable import MovieRouletteTuesdayTV

/// Holiday skin on Apple TV. Mirrors iOS HolidayTests.testResumeClearsStaleLowPowerAndRestartsAnimations
/// (tvOS has no Low Power Mode, so only the restart half applies).
final class TVHolidayTests: XCTestCase {
    /// 1.1.1 freeze: the pausable snow and wheel-light timelines could stay paused after the app came
    /// back from the background. Every resume must change the token the views use as their identity.
    func testResumeRestartsAnimations() {
        var motion = HolidayMotion()
        let first = motion.resumeCount
        motion.resume()
        XCTAssertNotEqual(motion.resumeCount, first, "timelines must be rebuilt on every resume")
        let second = motion.resumeCount
        motion.resume()
        XCTAssertNotEqual(motion.resumeCount, second, "and on every later resume too")
        XCTAssertTrue(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: false).animate)
        XCTAssertFalse(HolidaySkin.resolve(inSeason: true, themeOn: true, reduceMotion: true).animate)
    }
}
