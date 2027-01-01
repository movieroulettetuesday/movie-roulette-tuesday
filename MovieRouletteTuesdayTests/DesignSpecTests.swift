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
        XCTAssertEqual(DesignSpec.primary, .init(light: "#297881", dark: "#5BC2CC"))
        XCTAssertEqual(DesignSpec.secondary, .init(light: "#A25D1E", dark: "#F7C08A"))
        XCTAssertEqual(DesignSpec.surface.dark, "#1C2427")
        XCTAssertEqual(DesignSpec.surfaceContainerHigh.dark, "#26343A")
        XCTAssertEqual(DesignSpec.spacing, [4, 8, 12, 16, 24, 32, 48])
        XCTAssertEqual([DesignSpec.radiusSmall, DesignSpec.radiusMedium, DesignSpec.radiusLarge], [8, 12, 20])
        for role in [DesignSpec.primary, DesignSpec.onPrimary, DesignSpec.primaryStrong, DesignSpec.secondary, DesignSpec.surface, DesignSpec.textPrimary, DesignSpec.textSecondary, DesignSpec.brass, DesignSpec.brassLight] {
            XCTAssertNotNil(HexColor(role.light)); XCTAssertNotNil(HexColor(role.dark))
        }
    }

    /// Light-mode brand teal and peach, darkened just enough for WCAG 4.5:1
    /// small text on the three light surfaces. Dark tokens stay unchanged.
    func testPrimaryAndSecondaryLightContrastOnLightSurfaces() throws {
        let surfaces: [(String, String)] = [
            ("background", DesignSpec.background.light),
            ("surface", DesignSpec.surface.light),
            ("surfaceContainerHigh", DesignSpec.surfaceContainerHigh.light),
        ]
        XCTAssertEqual(surfaces.map(\.1), ["#F8F8F8", "#FFFFFF", "#EAF3F4"])

        let expected: [(String, String, [Double])] = [
            ("primary", DesignSpec.primary.light, [4.83, 5.12, 4.55]),
            ("secondary", DesignSpec.secondary.light, [4.80, 5.10, 4.52]),
        ]
        for (name, fgHex, ratios) in expected {
            let fg = try XCTUnwrap(HexColor(fgHex), name)
            for (index, surface) in surfaces.enumerated() {
                let bg = try XCTUnwrap(HexColor(surface.1), surface.0)
                let ratio = contrastRatio(fg, bg)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name) on \(surface.0)")
                XCTAssertEqual(ratio, ratios[index], accuracy: 0.01, "\(name) on \(surface.0)")
            }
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
