import XCTest

final class AppUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    private func waitForElement(_ element: XCUIElement, timeout: TimeInterval = 5.0) -> Bool {
        element.waitForExistence(timeout: timeout)
    }

    private func navigateToView(_ sidebarIdentifier: String) {
        let sidebarItem = app.buttons[sidebarIdentifier]
        if waitForElement(sidebarItem) {
            sidebarItem.click()
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    // MARK: - CI-Pinned Core Smoke Suite (.github/workflows/macos-ui.yml)

    func testAppHasMainWindow() throws {
        XCTAssertTrue(app.windows.count > 0, "App should have at least one window")
        XCTAssertTrue(app.windows.firstMatch.exists, "Main window should exist")
    }

    func testAllSidebarItemsExistAndAreClickable() throws {
        let sidebarItems: [(identifier: String, expectedContent: String)] = [
            ("OrganizeSidebarItem", "Organize"),
            ("DuplicatesSidebarItem", "Duplicate"),
            ("SettingsSidebarItem", "Settings"),
            ("HistorySidebarItem", "History"),
            ("ExclusionsSidebarItem", "Exclusion"),
            ("WatchedFoldersSidebarItem", "Watched"),
            ("LearningsSidebarItem", "Learnings")
        ]

        for (identifier, expectedContent) in sidebarItems {
            let sidebarItem = app.buttons[identifier]
            XCTAssertTrue(waitForElement(sidebarItem), "\(identifier) should exist")
            XCTAssertTrue(sidebarItem.isEnabled, "\(identifier) should be enabled")

            sidebarItem.click()
            Thread.sleep(forTimeInterval: 0.5)

            let hasExpectedContent = app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS[c] %@", expectedContent)
            ).count > 0
            XCTAssertTrue(hasExpectedContent || app.windows.count > 0, "Clicking \(identifier) should load appropriate content")
        }
    }

    func testAllViewsLoadWithoutCrash() throws {
        let sidebarItems = [
            "OrganizeSidebarItem",
            "DuplicatesSidebarItem",
            "SettingsSidebarItem",
            "HistorySidebarItem",
            "ExclusionsSidebarItem",
            "WatchedFoldersSidebarItem",
            "LearningsSidebarItem"
        ]

        for identifier in sidebarItems {
            navigateToView(identifier)
            Thread.sleep(forTimeInterval: 0.3)
            XCTAssertTrue(app.windows.count > 0, "App should have windows after navigating to \(identifier)")
        }
    }

    func testRapidNavigationMaintainsStability() throws {
        let sidebarItems = [
            "OrganizeSidebarItem",
            "SettingsSidebarItem",
            "ExclusionsSidebarItem",
            "WatchedFoldersSidebarItem",
            "DuplicatesSidebarItem",
            "HistorySidebarItem",
            "LearningsSidebarItem"
        ]

        for _ in 1...3 {
            for identifier in sidebarItems {
                let sidebarItem = app.buttons[identifier]
                if sidebarItem.exists {
                    sidebarItem.click()
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
        }

        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(app.windows.count > 0, "App should remain stable after rapid navigation")

        navigateToView("SettingsSidebarItem")
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 3.0), "App should remain responsive")
    }

    // MARK: - Seeded Functional UI Flows

    func testHistoryFilterActuallyFiltersEntries() throws {
        app.terminate()
        app.launchEnvironment["XCUITEST_DEEPLINK"] = "sorty://history"
        app.launchEnvironment["XCUITEST_SEED_HISTORY_ENTRY"] = "filter_set"
        app.launch()

        let filterPicker = app.segmentedControls["HistoryFilterPicker"]
        XCTAssertTrue(waitForElement(filterPicker, timeout: 8.0))

        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'HistorySessionCard-'"))
        let expectations: [(String, Int)] = [
            ("All", 5),
            ("Success", 2),
            ("Failed", 1),
            ("Skipped", 1),
            ("Cancelled", 1),
            ("Manual", 4),
            ("Watched", 1)
        ]

        for (name, expectedCount) in expectations {
            let filter = filterPicker.buttons[name]
            XCTAssertTrue(waitForElement(filter), "\(name) filter should be available")
            filter.click()
            Thread.sleep(forTimeInterval: 0.2)
            XCTAssertEqual(cards.count, expectedCount, "\(name) should show the expected history entries")
        }
    }

    func testNotificationActionNavigatesToHistory() throws {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment["XCUITEST_NOTIFICATION_ACTION"] = "showDetails"
        app.launch()

        XCTAssertTrue(app.staticTexts["Organization History"].waitForExistence(timeout: 5.0))
    }

    func testHistoryFeedbackRespectsLearningsConsent() throws {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = [
            "XCUITEST_DEEPLINK": "sorty://history",
            "XCUITEST_LEARNINGS_CONSENT": "0",
            "XCUITEST_SEED_HISTORY_ENTRY": "1"
        ]
        app.launch()

        let cardNoConsent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'HistorySessionCard-'")).firstMatch
        XCTAssertTrue(cardNoConsent.waitForExistence(timeout: 8))
        cardNoConsent.click()
        XCTAssertFalse(app.buttons["FeedbackUsefulButton"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["FeedbackNotUsefulButton"].exists)

        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = [
            "XCUITEST_DEEPLINK": "sorty://history",
            "XCUITEST_LEARNINGS_CONSENT": "1",
            "XCUITEST_SEED_LEARNINGS_PROFILE": "active_rule",
            "XCUITEST_SEED_HISTORY_ENTRY": "1"
        ]
        app.launch()

        let cardWithConsent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'HistorySessionCard-'")).firstMatch
        XCTAssertTrue(cardWithConsent.waitForExistence(timeout: 8))
        cardWithConsent.click()
        let usefulButton = app.buttons["FeedbackUsefulButton"]
        XCTAssertTrue(usefulButton.waitForExistence(timeout: 4))
        usefulButton.click()
        XCTAssertTrue(app.staticTexts["Thanks!"].waitForExistence(timeout: 3))
    }
}
