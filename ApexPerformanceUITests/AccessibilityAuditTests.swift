//
//  AppStoreScreenshotTests.swift
//  ApexPerformanceUITests
//

import XCTest

/// Accessibility audit (branch screens/a11y-audit only, not merged): the App Store screenshot
/// tour of the coach and client screens with the demo data, in three variants (normal, the
/// largest accessibility text size, dark appearance). On every screen it takes a screenshot and
/// runs Apple's accessibility audit (contrast, Dynamic Type, clipped text, hit regions, labels).
/// Issues don't fail the test: they are written to findings-<variant>-<role>.txt next to the PNGs.
final class AccessibilityAuditTests: XCTestCase {

    private var variant = "normal"
    private var role = ""
    private var findings: [String] = []


    private var app: XCUIApplication!
    private var outputDirectory: URL?
    private var screenshotIndex = 0

    override func setUpWithError() throws {
        continueAfterFailure = false

        app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            // Overrides a language picked earlier in the app's language switcher.
            "-appLanguage", "en",
            // Start logged out, every test logs in with its own account.
            "-uiTestResetLogin"
        ]
        if usesDemoData {
            app.launchArguments.append("-demoData")
        }

        // Simulator processes can write to the Mac's file system.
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

    func testClientNormal() throws { try run("normal", "client") }
    func testClientLargeText() throws { try run("largetext", "client") }
    func testClientDark() throws { try run("dark", "client") }
    func testCoachNormal() throws { try run("normal", "coach") }
    func testCoachLargeText() throws { try run("largetext", "coach") }
    func testCoachDark() throws { try run("dark", "coach") }

    private func run(_ variant: String, _ role: String) throws {
        self.variant = variant
        self.role = role
        screenshotIndex = 0
        switch variant {
        case "largetext":
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        case "dark":
            app.launchArguments += ["-appAppearance", "dark"]
        default:
            break
        }
        continueAfterFailure = true
        defer { writeFindings() }
        if role == "coach" { try runCoach() } else { try runClient() }
    }

    private func writeFindings() {
        guard let outputDirectory else { return }
        let text = findings.joined(separator: "\n") + "\n"
        try? text.write(to: outputDirectory.appendingPathComponent("findings-\(variant)-\(role).txt"), atomically: true, encoding: .utf8)
    }

    private func auditTypeName(_ type: XCUIAccessibilityAuditType) -> String {
        let names: [(XCUIAccessibilityAuditType, String)] = [
            (.contrast, "contrast"), (.elementDetection, "elementDetection"), (.hitRegion, "hitRegion"),
            (.sufficientElementDescription, "description"), (.dynamicType, "dynamicType"),
            (.textClipped, "textClipped"), (.trait, "trait")
        ]
        let matched = names.filter { type.contains($0.0) }.map(\.1)
        return matched.isEmpty ? "other(\(type.rawValue))" : matched.joined(separator: "+")
    }

    private func audit(_ fileName: String) {
        guard #available(iOS 17.0, *) else { return }
        do {
            try app.performAccessibilityAudit { issue in
                let element = issue.element
                let line = [self.variant, fileName, self.auditTypeName(issue.auditType), issue.compactDescription,
                            "label=\(element?.label ?? "")", "id=\(element?.identifier ?? "")",
                            "frame=\(element.map { NSCoder.string(for: $0.frame) } ?? "")"].joined(separator: "\t")
                self.findings.append(line)
                return true
            }
        } catch {
            findings.append("\(variant)\t\(fileName)\taudit-error\t\(error)")
        }
    }

    private func runCoach() throws {
        app.launch()
        try logIn(role: "COACH")

        try waitForTabs()
        XCTAssertTrue(tab("Clients").exists, "Not a coach account (no Clients tab)")

        // Today's overview, then the appointments calendar with requests above it.
        if tab("Appointments").exists {
            tab("Appointments").tap()
            waitForContent()
            takeScreenshot("coach", "today")
            let calendar = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Calendar")).firstMatch
            if calendar.waitForExistence(timeout: 3) {
                calendar.tap()
                waitForContent(seconds: 1)
            }
            takeScreenshot("coach", "appointments")
        }

        if tab("Requests").exists {
            tab("Requests").tap()
            waitForContent()
            takeScreenshot("coach", "appointment-requests")
        }

        // Workouts library.
        tab("Workouts").tap()
        waitForContent()
        takeScreenshot("coach", "workouts")

        // Workouts of one category, picked with the buttons above the list.
        let mobility = app.buttons["category-MobilityFlexibility"].firstMatch
        if mobility.waitForExistence(timeout: 5) {
            mobility.tap()
            waitForContent(seconds: 1)
            takeScreenshot("coach", "workout-categories")
            // Back to all workouts.
            mobility.tap()
            waitForContent(seconds: 1)
        }

        // A workout with the muscles it works.
        let workoutRow = app.buttons["workout-row"].firstMatch
        if workoutRow.waitForExistence(timeout: 5) {
            workoutRow.tap()
            waitForContent()
            scrollTo(app.otherElements["muscle-map-card"].firstMatch)
            takeScreenshot("coach", "workout-muscles")
            goBack()
        }

        // A training's form: big set fields, last time and quick set buttons.
        if tab("Trainings").exists {
            tab("Trainings").tap()
            // Ana's planned training: its exercises were done before.
            let rows = app.descendants(matching: .any).matching(identifier: "staff-training-row")
            let planned = rows.matching(NSPredicate(format: "label CONTAINS[c] %@", "Lower Body")).firstMatch
            _ = rows.firstMatch.waitForExistence(timeout: 10)
            let trainingRow = planned.exists ? planned : rows.firstMatch
            if trainingRow.exists {
                trainingRow.tap()
                waitForContent()
                let actions = element("training-actions")
                if actions.waitForExistence(timeout: 5) {
                    actions.tap()
                    let edit = element("edit-training")
                    if edit.waitForExistence(timeout: 3) {
                        edit.tap()
                        waitForContent()
                        // Up to the first exercise: its sets and the quick buttons.
                        let window = app.windows.firstMatch
                        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                            .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
                        waitForContent(seconds: 1)
                        takeScreenshot("coach", "training-form")
                        let close = app.buttons["training-form-close"].firstMatch
                        if close.exists { close.tap() }
                        waitForContent(seconds: 1)
                        if close.exists { dismissSheet() }
                    } else {
                        // Closes the menu.
                        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
                    }
                }
                goBack()
            }
        }

        // Chat with a client from the chat button in the top bar:
        // pictures and shared workouts.
        openChat(role: "coach")

        // Clients list.
        tab("Clients").tap()
        let clientRow = app.buttons["client-row"].firstMatch
        XCTAssertTrue(clientRow.waitForExistence(timeout: 15), "Coach has no clients to show")
        waitForContent()
        takeScreenshot("coach", "clients")

        // Client details: weight chart, body measurements and FMS.
        clientRow.tap()
        waitForContent()
        takeScreenshot("coach", "client-details")

        app.swipeUp()
        waitForContent(seconds: 1)
        takeScreenshot("coach", "client-progress")

        app.swipeUp()
        waitForContent(seconds: 1)
        takeScreenshot("coach", "client-measurements-fms")

        // Profile.
        tab("Profile").tap()
        waitForContent()
        takeScreenshot("coach", "profile")
    }

    private func runClient() throws {
        app.launch()

        // The app's language, changed at any time, here before logging in.
        allowSystemAlerts()
        let languageButton = app.buttons["login-language"].firstMatch
        if languageButton.waitForExistence(timeout: 10) {
            languageButton.tap()
            waitForContent(seconds: 1)
            takeScreenshot("client", "language")
            // Closes the menu without picking a language.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
            waitForContent(seconds: 1)
        }

        try logIn(role: "CLIENT")

        try waitForTabs()
        XCTAssertTrue(tab("Home").exists, "Not a client account (no Home tab)")

        // A changed goal and plan is shown over home once.
        waitForContent()
        if app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Got it")).firstMatch.exists {
            dismissSheet()
        }

        // Cooperation rules, accepted on entering the app.
        let acceptRules = app.buttons["rules-accept"].firstMatch
        if acceptRules.waitForExistence(timeout: 10) {
            waitForContent(seconds: 1)
            takeScreenshot("client", "cooperation-rules")
            app.buttons["rules-checkbox"].firstMatch.tap()
            // Accept is enabled once the checkbox is ticked.
            let enabled = NSPredicate(format: "isEnabled == true")
            _ = XCTWaiter.wait(for: [expectation(for: enabled, evaluatedWith: acceptRules)], timeout: 5)
            acceptRules.tap()
            waitForContent()
            XCTAssertFalse(acceptRules.exists, "Cooperation rules not accepted")
        }

        // Home with the next appointment.
        tab("Home").tap()
        waitForContent()
        takeScreenshot("client", "home")

        // Notifications behind the bell.
        let bell = app.buttons["notifications-bell"].firstMatch
        if bell.waitForExistence(timeout: 5) {
            bell.tap()
            waitForContent()
            takeScreenshot("client", "notifications")
            dismissSheet()
        }

        // Progress: body mass and circumferences, then training charts.
        let progressTile = app.buttons["progress-tile"].firstMatch
        if progressTile.waitForExistence(timeout: 5) {
            progressTile.tap()
            waitForContent()
            takeScreenshot("client", "body-progress")

            app.swipeUp()
            waitForContent(seconds: 1)
            takeScreenshot("client", "body-circumferences")

            let trainingProgress = app.buttons["training-progress-row"].firstMatch
            if trainingProgress.waitForExistence(timeout: 5) {
                trainingProgress.tap()
                waitForContent()
                takeScreenshot("client", "training-progress")
                goBack()
            }

            // Personal records from completed trainings.
            let records = app.buttons["personal-records-row"].firstMatch
            if !records.exists { app.swipeUp() }
            if records.waitForExistence(timeout: 5) {
                records.tap()
                waitForContent()
                takeScreenshot("client", "personal-records")
                goBack()
            }
        }

        // Package with booked appointments.
        tab("Home").tap()
        let packageCard = app.buttons["package-card"].firstMatch
        if packageCard.waitForExistence(timeout: 5) {
            packageCard.tap()
            waitForContent()
            takeScreenshot("client", "package")
        }

        // Appointments with booking (requests without the permission).
        (tab("Appointments").exists ? tab("Appointments") : tab("Requests")).tap()
        waitForContent()
        takeScreenshot("client", "appointments")

        // Sent requests with their status.
        let requestsButton = app.buttons["requests-button"].firstMatch
        if requestsButton.waitForExistence(timeout: 3) {
            requestsButton.tap()
            waitForContent()
            takeScreenshot("client", "requests")
            dismissSheet()
        }

        // Completed trainings and the details of the latest one.
        tab("Trainings").tap()
        waitForContent()
        takeScreenshot("client", "trainings")

        // Workouts from other devices (Apple Health), then back to all.
        let filter = app.segmentedControls["trainings-filter"].firstMatch
        if filter.waitForExistence(timeout: 5) {
            let other = filter.buttons["Other activities"]
            if other.exists {
                other.tap()
                waitForContent(seconds: 2)
                takeScreenshot("client", "external-activities")
                filter.buttons.element(boundBy: 0).tap()
                waitForContent(seconds: 1)
            }
        }

        let trainingRow = app.buttons["training-row"].firstMatch
        if trainingRow.waitForExistence(timeout: 5) {
            trainingRow.tap()
            waitForContent()
            takeScreenshot("client", "training-details")

            // An exercise of the training opens its workout and muscles.
            let exercise = app.buttons["exercise-link"].firstMatch
            if exercise.waitForExistence(timeout: 5) {
                exercise.tap()
                waitForContent()
                takeScreenshot("client", "workout")
                scrollTo(app.otherElements["muscle-map-card"].firstMatch)
                takeScreenshot("client", "workout-muscles")
                goBack()
            }
            goBack()
        }

        // Chat with the coach: pictures and shared workouts.
        openChat(role: "client")

        // Profile with credits.
        tab("Profile").tap()
        waitForContent()
        takeScreenshot("client", "profile")
    }

    // MARK: - Helpers

    /// role is COACH or CLIENT, matching the environment variable names.
    private var usesDemoData: Bool {
        ProcessInfo.processInfo.environment["APEX_SCREENSHOT_USE_SERVER"] != "1"
    }

    private func logIn(role: String) throws {
        let username: String
        let password: String
        if usesDemoData {
            // DemoAPI picks the coach or the client by the username.
            username = "demo.\(role.lowercased())"
            password = "demo"
        } else {
            let environment = ProcessInfo.processInfo.environment
            guard let serverUsername = environment["APEX_SCREENSHOT_\(role)_USERNAME"],
                  let serverPassword = environment["APEX_SCREENSHOT_\(role)_PASSWORD"],
                  !serverUsername.isEmpty, !serverPassword.isEmpty else {
                throw XCTSkip("Set APEX_SCREENSHOT_\(role)_USERNAME and APEX_SCREENSHOT_\(role)_PASSWORD in the scheme's Test environment variables.")
            }
            username = serverUsername
            password = serverPassword
        }

        allowSystemAlerts()
        let usernameField = app.textFields["login-username"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 10), "Login screen not shown")
        type(username, into: usernameField)

        let passwordField = app.secureTextFields["login-password"]
        type(password, into: passwordField)

        app.buttons["login-button"].tap()
        allowSystemAlerts()
        dismissSavePassword()
    }

    /// iPhones offer to save the password a few seconds after login, over the app.
    private func dismissSavePassword() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            for source in [springboard, app!] {
                let notNow = source.buttons["Not Now"]
                if notNow.exists {
                    notNow.tap()
                    waitForContent(seconds: 1)
                    return
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// Types into a field once it has the keyboard focus. The first tap can
    /// only close something over it (e.g. the language menu on the iPad).
    private func type(_ text: String, into field: XCUIElement) {
        for _ in 0..<5 {
            field.tap()
            if hasKeyboardFocus(field) { break }
            waitForContent(seconds: 1)
            if hasKeyboardFocus(field) { break }
        }
        field.typeText(text)
    }

    private func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// Closes a "Save Password?" prompt that is already showing, without
    /// waiting for one.
    private func closeLateSavePasswordPrompt() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for source in [springboard, app!] {
            let notNow = source.buttons["Not Now"]
            if notNow.exists {
                notNow.tap()
                waitForContent(seconds: 1)
                return
            }
        }
    }

    /// Answers the notification permission alert, which covers the app.
    private func allowSystemAlerts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow", "OK"] {
            let button = springboard.buttons[label]
            if button.waitForExistence(timeout: 3) { button.tap() }
        }
    }

    /// Opens the first conversation from the chat button (top bar of the
    /// tab's root screen) and closes the chat after.
    private func openChat(role: String) {
        // In the top bar, where an iPad may not show it as a plain button.
        let chatButton = element("chat-button")
        guard chatButton.waitForExistence(timeout: 5) else { return }
        chatButton.tap()
        let row = app.buttons["chat-row"].firstMatch
        if row.waitForExistence(timeout: 10) {
            row.tap()
            // Pictures load after the messages.
            waitForContent(seconds: 5)
            takeScreenshot(role, "chat")
            goBack()
        }
        let close = app.buttons["chat-close"].firstMatch
        if close.waitForExistence(timeout: 3) {
            close.tap()
        } else {
            dismissSheet()
        }
        waitForContent(seconds: 1)
    }

    /// Element with the accessibility identifier, whatever its type.
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Scrolls up until the element is on screen, a few times at most.
    private func scrollTo(_ element: XCUIElement) {
        for _ in 0..<5 {
            if element.exists && element.isHittable { break }
            app.swipeUp()
        }
        // The whole card on screen, not just its top above the tab bar.
        let screenHeight = app.windows.firstMatch.frame.height
        if element.exists && element.frame.maxY > screenHeight - 120 {
            app.swipeUp(velocity: .slow)
        }
        waitForContent(seconds: 1)
    }

    private func goBack() {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists { back.tap() }
        waitForContent(seconds: 1)
    }

    /// Closes the sheet on top: with its button when it has one, otherwise
    /// by tapping beside it (iPad) or dragging its grabber down (iPhone).
    private func dismissSheet() {
        for title in ["Got it", "Close", "Done"] {
            let button = app.buttons.matching(NSPredicate(format: "label ==[c] %@", title)).firstMatch
            if button.exists && button.isHittable {
                button.tap()
                waitForContent(seconds: 1)
                return
            }
        }
        if app.windows.firstMatch.frame.width > 700 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.065))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        }
        waitForContent(seconds: 1)
    }

    /// Tab by its English title. iPhones show the tabs at the bottom,
    /// iPads at the top where they aren't a tab bar for the tests.
    private func tab(_ title: String) -> XCUIElement {
        let inTabBar = app.tabBars.buttons[title]
        if inTabBar.exists { return inTabBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func waitForTabs() throws {
        XCTAssertTrue(tab("Profile").waitForExistence(timeout: 20), "Tabs not shown, is the login correct?")
    }

    /// Gives the API time to answer and images time to load.
    private func waitForContent(seconds: TimeInterval = 3) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func takeScreenshot(_ role: String, _ name: String) {
        // The "Save Password?" prompt can come late, over the next screen.
        closeLateSavePasswordPrompt()
        screenshotIndex += 1
        let fileName = String(format: "%@-%02d-%@", role, screenshotIndex, name)
        let screenshot = XCUIScreen.main.screenshot()

        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)

        if let outputDirectory {
            try? screenshot.pngRepresentation
                .write(to: outputDirectory.appendingPathComponent("\(variant)-\(fileName).png"))
        }
        audit(fileName)
    }
}
