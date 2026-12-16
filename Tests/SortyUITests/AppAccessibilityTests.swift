import XCTest

@MainActor
final class AppAccessibilityTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        launchApp()
    }

    override func tearDown() async throws {
        app = nil
    }

    private func launchApp(environment: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["XCUITEST_FORCE_MAIN_APP": "1"].merging(environment) { _, new in new }
        app.launch()
    }

    private func navigate(to sidebarIdentifier: String, screenIdentifier: String) throws {
        let sidebarItem = app.buttons[sidebarIdentifier]
        XCTAssertTrue(sidebarItem.waitForExistence(timeout: 5))
        sidebarItem.click()
        XCTAssertTrue(
            app.otherElements[screenIdentifier].waitForExistence(timeout: 5),
            "\(screenIdentifier) should appear before its accessibility audit"
        )
    }

    func testMainScreensAccessibilityAudits() throws {
        let screens: [(sidebar: String, screen: String)] = [
            ("OrganizeSidebarItem", "OrganizerScreen"),
            ("HistorySidebarItem", "HistoryScreen"),
            ("DuplicatesSidebarItem", "DuplicatesScreen"),
            ("WatchedFoldersSidebarItem", "WatchedFoldersScreen"),
            ("SettingsSidebarItem", "SettingsScreen")
        ]

        for (sidebar, screen) in screens {
            try navigate(to: sidebar, screenIdentifier: screen)
            if screen == "OrganizerScreen" {
                XCTAssertTrue(app.buttons["BrowseForFolderButton"].waitForExistence(timeout: 3))
            }
            try app.performAccessibilityAudit()
        }
    }

    func testOnboardingAccessibilityAudit() throws {
        app.terminate()
        launchApp(environment: [
            "XCUITEST_FORCE_MAIN_APP": "0",
            "XCUITEST_FORCE_ONBOARDING": "1",
            "XCUITEST_DISABLE_STORED_PROVIDER_CREDENTIALS": "1"
        ])
        XCTAssertTrue(app.otherElements["OnboardingView"].waitForExistence(timeout: 5))
        try app.performAccessibilityAudit()
    }

    func testPreviewAccessibilityAudit() throws {
        app.terminate()
        launchApp(environment: ["XCUITEST_SEED_PREVIEW": "1"])
        XCTAssertTrue(app.otherElements["OrganizationPreviewScreen"].waitForExistence(timeout: 8))
        try app.performAccessibilityAudit()
    }
}
