import XCTest
@testable import MovieRouletteTuesday
@testable import MRTCore

/// 1.2 design base: the shared values Android mirrors.
final class DesignSpecTests: XCTestCase {
    func testFallbackInitialSkipsLeadingArticles() {
        XCTAssertEqual(DesignSpec.fallbackInitial(for: "The Vanishing"), "V")
        XCTAssertEqual(DesignSpec.fallbackInitial(for: "A Nightmare on Elm Street"), "N")
        XCTAssertEqual(DesignSpec.fallbackInitial(for: "An American Werewolf in London"), "A")
        XCTAssertEqual(DesignSpec.fallbackInitial(for: "Possession"), "P")
        XCTAssertEqual(DesignSpec.fallbackInitial(for: "The"), "T", "a lone article is still the title")
        XCTAssertEqual(DesignSpec.fallbackInitial(for: "'night, Mother"), "N", "punctuation is skipped")
        XCTAssertEqual(DesignSpec.fallbackInitial(for: "2001: A Space Odyssey"), "2")
        XCTAssertEqual(DesignSpec.fallbackInitial(for: ""), "")
    }

    func testTokensMatchTheStyleSpec() {
        XCTAssertEqual(DesignSpec.primary, .init(light: "#2B7F88", dark: "#5BC2CC"))
        XCTAssertEqual(DesignSpec.surface.dark, "#1C2427")
        XCTAssertEqual(DesignSpec.surfaceContainerHigh.dark, "#26343A")
        XCTAssertEqual(DesignSpec.spacing, [4, 8, 12, 16, 24, 32, 48])
        XCTAssertEqual([DesignSpec.radiusSmall, DesignSpec.radiusMedium, DesignSpec.radiusLarge], [8, 12, 20])
        for role in [DesignSpec.primary, DesignSpec.onPrimary, DesignSpec.primaryStrong, DesignSpec.surface, DesignSpec.textPrimary, DesignSpec.textSecondary, DesignSpec.brass, DesignSpec.brassLight] {
            XCTAssertNotNil(HexColor(role.light)); XCTAssertNotNil(HexColor(role.dark))
        }
    }
}

/// 1.4 Liquid Glass pass: native glass from iOS 26, Clean Pro fallback on iOS 17-25.
final class LiquidGlassChromeTests: XCTestCase {
    func testLiquidGlassStartsAtOS26() {
        XCTAssertEqual(LiquidGlassChrome.firstLiquidGlassMajorVersion, 26)
        for major in [17, 18, 25] {
            XCTAssertEqual(LiquidGlassChrome.treatment(osMajorVersion: major), .cleanProFallback, "iOS \(major)")
        }
        for major in [26, 27, 28] {
            XCTAssertEqual(LiquidGlassChrome.treatment(osMajorVersion: major), .liquidGlass, "iOS \(major)")
        }
    }

    func testCurrentTreatmentMatchesRuntimeOS() {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCTAssertEqual(LiquidGlassChrome.current, major >= 26 ? .liquidGlass : .cleanProFallback)
    }
}
