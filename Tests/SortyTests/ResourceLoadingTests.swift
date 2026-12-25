import XCTest
@testable import SortyCore
@testable import SortyLib

@MainActor
final class ResourceLoadingTests: XCTestCase {
    func testBundledAssetsBundleResolverAndProviderMetadataLoadSafely() async throws {
        XCTAssertNil(SortyResources.image(named: "NonExistentImage12345"))

        for iconName in ["AppIcon-Release", "AppIcon-Debug"] {
            let image = SortyResources.image(named: iconName, withExtension: "png")
            XCTAssertNotNil(image, "\(iconName) should load without Bundle.module")
            XCTAssertGreaterThan(image?.size.width ?? 0, 2)
        }

        let labelImage = SortyResources.menuBarLabelNSImage()
        XCTAssertGreaterThan(labelImage.size.width, 0)
        XCTAssertGreaterThan(labelImage.size.height, 0)
        XCTAssertFalse(labelImage.isTemplate)

        for activity in MenuBarActivity.allCases {
            for nativeStyle in [false, true] {
                let name = activity.iconResourceName(usesAppleNativeStyle: nativeStyle)
                let loaded = await SortyResources.menuBarImage(named: name)
                let icon = try XCTUnwrap(loaded, name)
                XCTAssertEqual(icon.size.width, 20, name)
                XCTAssertEqual(icon.representations.first?.pixelsWide, 40, name)
            }
        }

        let bundle = SortyResources.bundle
        XCTAssertFalse(bundle.bundlePath.isEmpty)
        XCTAssertNotNil(bundle.resourceURL)

        for provider in AIProvider.allCases {
            XCTAssertFalse(provider.displayName.isEmpty)
            XCTAssertFalse(provider.logoImageName.isEmpty)
        }
    }

    func testMenuBarControllerActivityPrecedenceModesAndGreeting() async {
        let controller = MenuBarController()
        XCTAssertEqual(controller.activity, .idle)

        controller.setActivity(.organizing, sourceID: "organization")
        controller.setActivity(.duplicateScanning, sourceID: "duplicates")
        XCTAssertEqual(controller.activity, .duplicateScanning)

        controller.setActivity(.learning, sourceID: "organization")
        XCTAssertEqual(controller.activity, .learning)
        controller.setActivity(nil, sourceID: "organization")
        XCTAssertEqual(controller.activity, .duplicateScanning)
        controller.setActivity(nil, sourceID: "duplicates")
        XCTAssertEqual(controller.activity, .idle)

        controller.updateOrganizationActivity(state: .scanning, mode: .renameOnly, sourceID: "manual")
        XCTAssertEqual(controller.activity, .renaming)
        controller.updateOrganizationActivity(state: .organizing, mode: .organize, sourceID: "watched", isWatchedFolder: true)
        XCTAssertEqual(controller.activity, .watchedFolder)
        controller.updateOrganizationActivity(state: .ready, mode: .organize, sourceID: "watched", isWatchedFolder: true)
        XCTAssertEqual(controller.activity, .renaming)

        controller.showGreeting(for: .milliseconds(20))
        XCTAssertEqual(controller.activity, .greeting)
        try? await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(controller.activity, .renaming)
    }
}
