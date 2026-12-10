import XCTest

/// UI smoke tests. They run with HALCYON_UI_TEST_TRASH set, which replaces the real Trash with a
/// provider that refuses every move — so a UI test can never touch a real file.
final class HalcyonUITests: XCTestCase {
    private func launch(appearance: String = "system") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HALCYON_UI_TEST_TRASH"] = "1"
        app.launchArguments += ["-hasCompletedOnboarding", "YES", "-skipSplash", "YES", "-appearance", appearance]
        app.launch()
        return app
    }

    override func setUp() {
        continueAfterFailure = false
    }

    func testDashboardShowsRealMacInformation() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Your Mac at a glance."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["This Mac"].exists)
        XCTAssertTrue(app.buttons["Run Smart Scan"].exists)
    }

    func testEverySidebarItemOpensItsPage() {
        let app = launch()
        let pages = ["Smart Scan", "System Junk", "Application Cache", "Large Files", "Duplicate Finder", "Browser Cleanup",
                     "Uninstaller", "Leftover Files", "Malware Scanner", "Security Overview", "Disk Analyzer",
                     "Startup Items", "Activity Overview", "Scan History", "Permissions", "About"]
        for page in pages {
            let row = app.outlines.staticTexts[page].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "Missing sidebar item \(page)")
            row.click()
            XCTAssertTrue(app.staticTexts[page].waitForExistence(timeout: 5), "Page \(page) did not open")
        }
    }

    func testScanNeverOpensCleanupWithoutSelection() {
        let app = launch()
        app.outlines.staticTexts["System Junk"].firstMatch.click()
        let start = app.buttons["Start Scan"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.click()
        // After scanning, deselecting everything must disable "Clean Selected…".
        let deselect = app.buttons["Deselect All"].firstMatch
        if deselect.waitForExistence(timeout: 60), deselect.isEnabled {
            deselect.click()
        }
        let clean = app.buttons["Clean Selected…"].firstMatch
        if clean.waitForExistence(timeout: 5) {
            XCTAssertFalse(clean.isEnabled)
        }
    }

    func testDarkModeLaunches() {
        let app = launch(appearance: "dark")
        XCTAssertTrue(app.staticTexts["Your Mac at a glance."].waitForExistence(timeout: 10))
    }

    func testLightModeLaunches() {
        let app = launch(appearance: "light")
        XCTAssertTrue(app.staticTexts["Your Mac at a glance."].waitForExistence(timeout: 10))
    }
}
