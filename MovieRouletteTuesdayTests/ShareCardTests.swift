import XCTest
import SwiftUI
import UIKit
@testable import MovieRouletteTuesday
@testable import MRTCore
import MRTShared

/// The 1.3 share card (Wheel A): follows the app's appearance (light or dark), the Infamous
/// Jackpot card stays dark gold in both, and the export is always 1080×1350.
@MainActor
final class ShareCardTests: XCTestCase {
    private func reveal(jackpot: Bool = false) -> RouletteViewModel.Reveal {
        .init(id: UUID(),
              movie: Movie(id: "the-outsiders-1983", title: "The Outsiders", year: 1983, genre: "Drama",
                           categories: ["cat-prestige"], episodeIds: []),
              category: RouletteCategory(id: "cat-prestige", name: "Prestige", colorHex: "#6D597A"),
              spinCount: 1, isJackpot: jackpot)
    }

    private func categories() async throws -> [RouletteCategory] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "movies", withExtension: "json"))
        return try await FileCatalogSource(fileURL: url).loadCatalog().categories
    }

    private let episode = "Discussed on The Outsiders (S4E34)"

    private func card(jackpot: Bool = false, scheme: ColorScheme, categories: [RouletteCategory]) throws -> UIImage {
        try XCTUnwrap(ShareCardRenderer.uiImage(for: reveal(jackpot: jackpot), episodeText: episode,
                                                categories: categories, scheme: scheme))
    }

    /// RGB (0...255) of the pixel at (x, y) of the image, in export pixels.
    private func pixel(_ image: UIImage, _ x: Int, _ y: Int) throws -> (r: Int, g: Int, b: Int) {
        let cg = try XCTUnwrap(image.cgImage)
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = try XCTUnwrap(CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }

    private func near(_ p: (r: Int, g: Int, b: Int), _ hex: String, tolerance: Int = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let c = HexColor(hex)!
        let want = (Int((c.red * 255).rounded()), Int((c.green * 255).rounded()), Int((c.blue * 255).rounded()))
        XCTAssertTrue(abs(p.r - want.0) <= tolerance && abs(p.g - want.1) <= tolerance && abs(p.b - want.2) <= tolerance,
                      "pixel \(p) is not near \(hex)", file: file, line: line)
    }

    func testStylePicksCardFromSchemeAndJackpot() {
        XCTAssertEqual(ShareCardView.Style.resolve(isJackpot: false, scheme: .light), .light)
        XCTAssertEqual(ShareCardView.Style.resolve(isJackpot: false, scheme: .dark), .dark)
        XCTAssertEqual(ShareCardView.Style.resolve(isJackpot: true, scheme: .light), .jackpot)
        XCTAssertEqual(ShareCardView.Style.resolve(isJackpot: true, scheme: .dark), .jackpot)
    }

    func testExportIs1080By1350ForEveryCard() async throws {
        let cats = try await categories()
        for (jackpot, scheme) in [(false, ColorScheme.light), (false, .dark), (true, .light), (true, .dark)] {
            let image = try card(jackpot: jackpot, scheme: scheme, categories: cats)
            let cg = try XCTUnwrap(image.cgImage)
            XCTAssertEqual(cg.width, 1080, "jackpot \(jackpot) \(scheme)")
            XCTAssertEqual(cg.height, 1350, "jackpot \(jackpot) \(scheme)")
        }
        // No categories (catalog not loaded): the card still exports at full size, without the wheel.
        XCTAssertEqual(try card(scheme: .light, categories: []).cgImage?.width, 1080)
    }

    func testLightSchemeRendersLightCardAndDarkSchemeRendersDarkCard() async throws {
        let cats = try await categories()
        let light = try card(scheme: .light, categories: cats)
        let dark = try card(scheme: .dark, categories: cats)
        // Background (left edge) and result panel (left of the title).
        near(try pixel(light, 20, 700), "#F0F5F6", tolerance: 14)
        near(try pixel(light, 100, 900), "#FFFFFF", tolerance: 3)
        near(try pixel(dark, 20, 700), "#0F1618", tolerance: 8)
        near(try pixel(dark, 100, 900), "#182022", tolerance: 4)
        XCTAssertNotEqual(light.pngData(), dark.pngData())
    }

    func testJackpotCardIsTheSameDarkGoldCardInLightAndDark() async throws {
        let cats = try await categories()
        let inLight = try card(jackpot: true, scheme: .light, categories: cats)
        let inDark = try card(jackpot: true, scheme: .dark, categories: cats)
        XCTAssertEqual(inLight.pngData(), inDark.pngData(), "the jackpot ignores the appearance")
        near(try pixel(inLight, 3, 700), "#F2C14E", tolerance: 3)      // gold border
        near(try pixel(inLight, 100, 900), "#1C2427", tolerance: 4)    // jackpot panel
        near(try pixel(inLight, 20, 700), "#0F1618", tolerance: 8)     // dark background
    }

    func testWheelSitsBetweenHeaderAndPanel() async throws {
        let cats = try await categories()
        let with = try card(scheme: .light, categories: cats)
        let without = try card(scheme: .light, categories: [])
        XCTAssertNotEqual(with.pngData(), without.pngData())
        // Between the header and the panel (x 400...680, y 300...560 px) the wheel replaces the plain background.
        var differing = 0, total = 0
        for x in stride(from: 400, to: 680, by: 20) {
            for y in stride(from: 300, to: 560, by: 20) {
                let a = try pixel(with, x, y), b = try pixel(without, x, y)
                total += 1
                if abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) > 40 { differing += 1 }
            }
        }
        XCTAssertGreaterThan(Double(differing) / Double(total), 0.5, "the wheel art fills the middle of the card")
    }

    func testLongTitleStillFitsTheSameCard() async throws {
        let cats = try await categories()
        var r = reveal()
        r = .init(id: r.id, movie: Movie(id: "long", title: "Dr. Strangelove or: How I Learned to Stop Worrying and Love the Bomb",
                                         year: 1964, genre: "Dark Comedy", categories: [], episodeIds: []),
                  category: r.category, spinCount: 1)
        let image = try XCTUnwrap(ShareCardRenderer.uiImage(for: r, episodeText: episode, categories: cats, scheme: .dark))
        XCTAssertEqual(image.cgImage?.width, 1080)
        XCTAssertEqual(image.cgImage?.height, 1350)
        if let dir = ProcessInfo.processInfo.environment["MRT_SHARE_CARD_DIR"] {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try XCTUnwrap(image.pngData()).write(to: URL(fileURLWithPath: dir).appendingPathComponent("long-title-dark.png"))
        }
    }

    /// Writes the cards to `MRT_SHARE_CARD_DIR` (TEST_RUNNER_ env var) for review; otherwise a no-op.
    func testExportCardsForReview() async throws {
        guard let dir = ProcessInfo.processInfo.environment["MRT_SHARE_CARD_DIR"] else { return }
        let cats = try await categories()
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for (name, jackpot, scheme) in [("share-card-light", false, ColorScheme.light),
                                        ("share-card-dark", false, .dark),
                                        ("share-card-jackpot", true, .dark)] {
            let data = try XCTUnwrap(card(jackpot: jackpot, scheme: scheme, categories: cats).pngData())
            try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
