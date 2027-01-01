import XCTest

/// Shared launch, screenshot, and HIG helpers for the usability suite.
enum Usability {
    static var deviceTag: String {
        if UIDevice.current.userInterfaceIdiom == .pad { return "ipad13" }
        let width = min(UIScreen.main.bounds.width, UIScreen.main.bounds.height)
        return width <= 375 ? "iphonese" : "iphone17"
    }

    static var modeTag: String {
        let env = ProcessInfo.processInfo.environment
        let appearance = env["MRT_USABILITY_APPEARANCE"] ?? "light"
        let text = env["MRT_USABILITY_TEXT"] ?? "default"
        if text != "default" { return "\(appearance)-\(text)" }
        return appearance
    }

    static func applyConfiguration() {
        let env = ProcessInfo.processInfo.environment
        if env["MRT_USABILITY_APPEARANCE"] == "dark" {
            // Applied by the host via simctl when the plan sets the env; tests also
            // pass the matching launch argument so the app's own chrome follows.
        }
    }

    static func launchArguments(tab: String? = nil, extra: [String] = []) -> [String] {
        var args = ["-MRTNoSplash", "-MRTMockCommunity", "-MRTUITest"]
        if let tab { args += ["-MRTStartTab", tab] }
        let env = ProcessInfo.processInfo.environment
        if env["MRT_USABILITY_APPEARANCE"] == "dark" {
            args += ["-MRTAppearance", "dark"]
        }
        switch env["MRT_USABILITY_TEXT"] {
        case "xxxl":
            args += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        case "ax5":
            args += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        default:
            break
        }
        return args + extra
    }

    static func launch(_ app: XCUIApplication, tab: String? = nil, extra: [String] = []) {
        app.launchArguments = launchArguments(tab: tab, extra: extra)
        app.launch()
    }

    static func shot(_ app: XCUIApplication, _ test: XCTestCase, area: String, index: Int) {
        let name = String(format: "u-%02d-%@-%@-%@", index, area, deviceTag, modeTag)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }

    static func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// iPhone uses a tab bar; iPad exposes the same destinations as tabs without a TabBar.
    static func openTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.descendants(matching: .tab).matching(NSPredicate(format: "label == %@", name)).firstMatch
        if tab.waitForExistence(timeout: 4) {
            tab.tap()
            return
        }
        let button = app.buttons[name]
        XCTAssertTrue(button.waitForExistence(timeout: 4), "tab \(name)")
        button.tap()
    }

    /// HIG: interactive controls should be at least 44×44 pt. System toolbar
    /// items are recorded separately because iOS draws them at 36 pt.
    static func assertTapTarget(_ element: XCUIElement, name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "\(name) missing", file: file, line: line)
        let frame = element.frame
        XCTAssertGreaterThanOrEqual(frame.width, 44, "\(name) width \(frame.width) < 44", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.height, 44, "\(name) height \(frame.height) < 44", file: file, line: line)
    }

    static func assertNoEllipsis(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let texts = app.staticTexts.allElementsBoundByIndex.prefix(80)
        for text in texts {
            let label = text.label
            if label.contains("…") || label.hasSuffix("...") {
                XCTFail("Truncated label: \(label)", file: file, line: line)
            }
        }
    }
}
