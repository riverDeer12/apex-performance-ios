//
//  CoachCalendarScreenshotTests.swift
//  ApexPerformanceUITests
//

import XCTest

/// Screenshots of a coach in their own client profile: the trainings
/// month calendar, a chosen day, the next month and the import sheet.
/// Runs with the demo data (-demoData -demoCoachAsClient), in Croatian,
/// light and dark. PNGs go to ~/Desktop/ApexScreenshots/<device>/ on the
/// Mac and to the test report.
final class CoachCalendarScreenshotTests: XCTestCase {

    private var app: XCUIApplication!
    private var outputDirectory: URL?
    private var screenshotIndex = 0

    override func setUpWithError() throws {
        continueAfterFailure = false

        app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(hr)",
            "-AppleLocale", "hr_HR",
            "-appLanguage", "hr",
            "-uiTestResetLogin",
            "-demoData",
            "-demoCoachAsClient"
        ]

        let environment = ProcessInfo.processInfo.environment
        if let hostHome = environment["SIMULATOR_HOST_HOME"] {
            let device = environment["SIMULATOR_DEVICE_NAME"] ?? "Simulator"
            let directory = URL(fileURLWithPath: hostHome)
                .appendingPathComponent("Desktop/ApexScreenshots")
                .appendingPathComponent(device)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            outputDirectory = directory
        }
    }

    func testCoachCalendarScreenshots() throws {
        app.launch()
        logIn()

        XCTAssertTrue(tab("Profil").waitForExistence(timeout: 20), "Tabs not shown")
        wait()
        acceptRulesIfShown()
        closeSheetIfShown()

        tab("Treninzi").tap()
        let calendar = element("trainings-calendar")
        XCTAssertTrue(calendar.waitForExistence(timeout: 10), "The calendar is not the coach's first filter")
        wait()
        takeScreenshot("calendar")

        // A day with a planned training: its trainings below the calendar.
        let planned = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Upper Body Strength"))
        if planned.count > 0 {
            planned.element(boundBy: planned.count - 1).tap()
            wait(1)
            app.swipeUp()
            wait(1)
            takeScreenshot("calendar-day")
            app.swipeDown()
            wait(1)
        }

        // Next month by swiping, then back with "Danas".
        calendar.swipeLeft()
        wait(1)
        takeScreenshot("calendar-next-month")
        let today = app.buttons["Danas"].firstMatch
        if today.exists { today.tap() }
        wait(1)

        // The other filters still work: "Svi" with the planned trainings.
        let filter = app.segmentedControls["trainings-filter"].firstMatch
        if filter.waitForExistence(timeout: 3) {
            filter.buttons["Svi"].tap()
            wait(1)
            takeScreenshot("all-with-planned")
            filter.buttons["Kalendar"].tap()
            wait(1)
        }

        // Import sheet, then the template ready to share.
        let open = element("training-import-open")
        XCTAssertTrue(open.waitForExistence(timeout: 5), "No import button")
        open.tap()
        XCTAssertTrue(element("training-import-choose").waitForExistence(timeout: 5), "Import sheet not shown")
        wait(1)
        takeScreenshot("import")
        let template = element("training-import-template")
        if template.exists {
            template.tap()
            _ = element("training-import-template-share").waitForExistence(timeout: 5)
            wait(1)
            takeScreenshot("import-template")
        }
        closeSheetIfShown()

        // Dark appearance: the app's own setting (appAppearance) overrides the
        // system's, so it is set at launch; the login is kept.
        app.terminate()
        app.launchArguments.removeAll { $0 == "-uiTestResetLogin" }
        app.launchArguments += ["-appAppearance", "dark"]
        app.launch()
        XCTAssertTrue(tab("Profil").waitForExistence(timeout: 20), "Tabs not shown after relaunch")
        wait()
        acceptRulesIfShown()
        closeSheetIfShown()
        tab("Treninzi").tap()
        XCTAssertTrue(element("trainings-calendar").waitForExistence(timeout: 10), "No calendar after relaunch")
        wait()
        takeScreenshot("calendar-dark")
    }

    // MARK: - Helpers

    private func logIn() {
        allowSystemAlerts()
        let username = app.textFields["login-username"]
        XCTAssertTrue(username.waitForExistence(timeout: 10), "Login screen not shown")
        type("demo.client", into: username)
        type("demo", into: app.secureTextFields["login-password"])
        app.buttons["login-button"].tap()
        allowSystemAlerts()
        dismissSavePassword()
    }

    private func acceptRulesIfShown() {
        let accept = app.buttons["rules-accept"].firstMatch
        guard accept.waitForExistence(timeout: 8) else { return }
        app.buttons["rules-checkbox"].firstMatch.tap()
        let enabled = NSPredicate(format: "isEnabled == true")
        _ = XCTWaiter.wait(for: [expectation(for: enabled, evaluatedWith: accept)], timeout: 5)
        accept.tap()
        wait()
    }

    private func closeSheetIfShown() {
        for title in ["U redu", "Zatvori", "Gotovo"] {
            let button = app.buttons.matching(NSPredicate(format: "label ==[c] %@", title)).firstMatch
            if button.exists && button.isHittable {
                button.tap()
                wait(1)
                return
            }
        }
    }

    private func type(_ text: String, into field: XCUIElement) {
        for _ in 0..<5 {
            field.tap()
            if (field.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            wait(1)
        }
        field.typeText(text)
    }

    private func dismissSavePassword() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            for source in [springboard, app!] {
                for label in ["Not Now", "Ne sada"] where source.buttons[label].exists {
                    source.buttons[label].tap()
                    wait(1)
                    return
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    private func allowSystemAlerts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow", "OK", "Dopusti", "U redu"] {
            let button = springboard.buttons[label]
            if button.waitForExistence(timeout: 2) { button.tap() }
        }
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tab(_ title: String) -> XCUIElement {
        let inTabBar = app.tabBars.buttons[title]
        if inTabBar.exists { return inTabBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func wait(_ seconds: TimeInterval = 3) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func takeScreenshot(_ name: String) {
        screenshotIndex += 1
        let fileName = String(format: "coach-as-client-%02d-%@", screenshotIndex, name)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
        if let outputDirectory {
            try? screenshot.pngRepresentation.write(to: outputDirectory.appendingPathComponent("\(fileName).png"))
        }
    }
}
