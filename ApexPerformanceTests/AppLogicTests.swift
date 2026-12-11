//
//  AppLogicTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

/// Error messages, where notifications and links open, tab resets, App Store
/// update check, dates as the API sends and takes them, the widget data,
/// the body of POST actions and exercise video links.
final class AppLogicTests: XCTestCase {

    private func localized(_ key: String) -> String {
        String(localized: String.LocalizationValue(key))
    }

    // MARK: - Error messages

    func testConnectionErrorsHaveTheirOwnMessages() {
        XCTAssertEqual(mapError(URLError(.notConnectedToInternet)), localized("error_no_internet"))
        XCTAssertEqual(mapError(URLError(.timedOut)), localized("error_timed_out"))
        XCTAssertEqual(mapError(URLError(.cannotFindHost)), localized("error_network"))
    }

    func testAnExpiredSessionSaysSo() {
        XCTAssertEqual(mapError(AuthError.unauthorized), localized("session_expired"))
    }

    func testValidationErrorsShowTheFieldAndTheTranslatedCode() throws {
        let response = try JSONDecoder().decode(ApiErrorResponse.self, from: Data(
            #"{"statusCode":400,"message":"Validation failed","errors":{"email":["1000"]}}"#.utf8))
        XCTAssertEqual(mapError(ApiError.validation(response)), "Email: \(localized("1000"))")
    }

    func testWithoutFieldErrorsTheMessageIsTranslated() throws {
        let response = try JSONDecoder().decode(ApiErrorResponse.self, from: Data(
            #"{"statusCode":400,"message":"1001","errors":null}"#.utf8))
        XCTAssertEqual(mapError(ApiError.validation(response)), localized("1001"))
        XCTAssertNotEqual(localized("1001"), "1001", "API error codes have translations")
        // A message without a translation is shown as it is.
        let plain = try JSONDecoder().decode(ApiErrorResponse.self, from: Data(
            #"{"statusCode":500,"message":"Something odd"}"#.utf8))
        XCTAssertEqual(mapError(ApiError.validation(plain)), "Something odd")
    }

    func testServerAndUnexpectedErrors() {
        XCTAssertEqual(mapError(ApiError.server(message: "error_something_went_wrong")),
                       localized("error_something_went_wrong"))
        let decodingError = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad"))
        XCTAssertEqual(mapError(decodingError), localized("error_unexpected_response"))
        XCTAssertEqual(mapError(CocoaError(.fileNoSuchFile)), localized("error_something_went_wrong"))
    }

    func testOfflineAndCancelledErrors() {
        for code: URLError.Code in [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
                                    .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff] {
            XCTAssertTrue(URLError(code).isOffline, "\(code)")
        }
        // A server that refused the training is no reason to keep it for later.
        XCTAssertFalse(URLError(.badServerResponse).isOffline)
        XCTAssertFalse(ApiError.server(message: "x").isOffline)

        XCTAssertTrue(CancellationError().isCancellation)
        XCTAssertTrue(URLError(.cancelled).isCancellation)
        XCTAssertFalse(URLError(.timedOut).isCancellation)
    }

    // MARK: - Notifications and links

    @MainActor
    private func freshRouter() -> NotificationRouter {
        let router = NotificationRouter.shared
        router.pendingTab = nil
        router.pendingConversationId = nil
        router.pendingTrainingId = nil
        router.pendingAppointmentId = nil
        router.opensAppointmentRequests = false
        return router
    }

    @MainActor
    func testEveryNotificationTypeOpensItsScreen() {
        let expected: [String: AppTab] = [
            "training": .trainings,
            "training_end_reminder": .trainings,
            "chat_message": .chat,
            "appointment_request": .appointmentRequests,
            "appointment_updated": .appointments,
            "appointment_reminder": .appointments,
            "body_measurement": .bodyMeasurements,
            "client_goal": .home,
            "monthly_review": .home,
            "monthly_review_reminder": .clients,
            "package_reminder": .package
        ]
        for (type, tab) in expected {
            let router = freshRouter()
            router.handle(notificationType: type)
            XCTAssertEqual(router.pendingTab, tab, type)
        }
        let router = freshRouter()
        router.handle(notificationType: "something_new")
        XCTAssertNil(router.pendingTab)
    }

    @MainActor
    func testNotificationsCarryTheirItem() {
        let id = UUID()
        var router = freshRouter()
        router.handle(notificationType: "chat_message", conversationId: id.uuidString)
        XCTAssertEqual(router.pendingConversationId, id)

        router = freshRouter()
        router.handle(notificationType: "training", trainingId: id.uuidString)
        XCTAssertEqual(router.pendingTrainingId, id)

        router = freshRouter()
        router.handle(notificationType: "appointment_reminder", appointmentId: id.uuidString)
        XCTAssertEqual(router.pendingAppointmentId, id)

        router = freshRouter()
        router.handle(notificationType: "training", trainingId: "not-an-id")
        XCTAssertNil(router.pendingTrainingId)
        XCTAssertEqual(router.pendingTab, .trainings)
        _ = freshRouter()
    }

    @MainActor
    func testLiveActivityAndWidgetLinks() throws {
        let id = UUID()
        var router = freshRouter()
        router.handle(url: try XCTUnwrap(URL(string: "apexperformance://training/\(id.uuidString)")))
        XCTAssertEqual(router.pendingTab, .trainings)
        XCTAssertEqual(router.pendingTrainingId, id)

        router = freshRouter()
        router.handle(url: try XCTUnwrap(URL(string: "apexperformance://appointment/\(id.uuidString)")))
        XCTAssertEqual(router.pendingTab, .appointments)
        XCTAssertEqual(router.pendingAppointmentId, id)

        router = freshRouter()
        router.handle(url: try XCTUnwrap(URL(string: "apexperformance://appointments")))
        XCTAssertEqual(router.pendingTab, .appointments)

        router = freshRouter()
        router.handle(url: try XCTUnwrap(URL(string: "apexperformance://home")))
        XCTAssertEqual(router.pendingTab, .home)

        // A training not saved yet: the open form stays as it is.
        router = freshRouter()
        router.handle(url: try XCTUnwrap(URL(string: "apexperformance://training")))
        XCTAssertNil(router.pendingTab)

        // Other apps' links are ignored.
        router.handle(url: try XCTUnwrap(URL(string: "https://example.com/home")))
        XCTAssertNil(router.pendingTab)
        _ = freshRouter()
    }

    // MARK: - Tabs

    func testATabOpensAtItsFirstScreenOnlyWhenAScreenWasPushedOverIt() {
        let roots = TabRoots()
        roots.selectedTab = .appointments
        roots.set(.appointments, visible: true)
        XCTAssertFalse(roots.isShowingPushedScreen(.appointments))

        // Its first screen went away while the tab is open: a screen was pushed.
        roots.set(.appointments, visible: false)
        XCTAssertTrue(roots.isShowingPushedScreen(.appointments))

        // Gone because another tab was opened: not a pushed screen.
        roots.set(.workouts, visible: true)
        roots.selectedTab = .appointments
        roots.set(.workouts, visible: false)
        XCTAssertFalse(roots.isShowingPushedScreen(.workouts))

        roots.reset(.appointments)
        XCTAssertFalse(roots.isShowingPushedScreen(.appointments))
    }

    // MARK: - App Store update

    func testVersionsAreComparedNumberByNumber() {
        XCTAssertTrue(AppUpdateChecker.isVersion("1.10", newerThan: "1.9"))
        XCTAssertTrue(AppUpdateChecker.isVersion("2.0", newerThan: "1.19"))
        XCTAssertTrue(AppUpdateChecker.isVersion("1.19.1", newerThan: "1.19"))
        XCTAssertFalse(AppUpdateChecker.isVersion("1.19", newerThan: "1.19.0"))
        XCTAssertFalse(AppUpdateChecker.isVersion("1.18", newerThan: "1.19"))
        XCTAssertFalse(AppUpdateChecker.isVersion("1.19", newerThan: "1.19"))
    }

    // MARK: - Dates

    @MainActor
    func testAPIDatesWithAndWithoutMilliseconds() throws {
        struct Holder: Decodable { let at: Date }
        let decode = { (string: String) throws -> Date in
            try APIClient.decoder.decode(Holder.self, from: Data(#"{"at":"\#(string)"}"#.utf8)).at
        }
        XCTAssertEqual(try decode("2027-01-15T09:00:00+01:00"), Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(try decode("2027-01-15T08:00:00.250Z").timeIntervalSince1970, 1_800_000_000.25, accuracy: 0.001)
        XCTAssertThrowsError(try decode("15.01.2027."))
    }

    func testADayIsSentAsTheDayOnThePhonesCalendar() throws {
        var components = DateComponents()
        components.year = 2026
        components.month = 10
        components.day = 26
        components.hour = 0
        components.minute = 30
        let justAfterMidnight = try XCTUnwrap(Calendar.current.date(from: components))
        XCTAssertEqual(DateManager.apiDateFormatter.string(from: justAfterMidnight), "2026-10-26")
    }

    // MARK: - Home screen widget

    func testWidgetDataIsSharedThroughTheAppGroup() {
        XCTAssertEqual(HomeWidgetSnapshot.appGroupId, "group.\(Bundle.main.bundleIdentifier ?? "")")
        XCTAssertTrue(HomeWidgetSnapshot.appGroupId.hasPrefix("group.software.rdd.ApexPerformance"))
    }

    func testWidgetDataSurvivesEncoding() throws {
        let snapshot = HomeWidgetSnapshot(
            role: .client, languageCode: "hr", title: "Sljedeći trening", emptyText: "Nema zakazanih termina",
            appointmentId: UUID(), appointmentStart: Date(timeIntervalSince1970: 1_800_000_000),
            personName: "Luka Marić", packageText: "5 / 12", packageLabel: "Moj paket",
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let decoded = try JSONDecoder().decode(HomeWidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded, snapshot)
    }

    // MARK: - Requests

    // IIS needs a Content-Length on a POST; actions without data send "{}".
    @MainActor
    func testActionsWithoutDataSendAnEmptyJSONObject() throws {
        let object = try JSONSerialization.jsonObject(with: APIClient.emptyBody) as? [String: Any]
        XCTAssertNotNil(object)
        XCTAssertEqual(object?.count, 0)
        XCTAssertFalse(APIClient.emptyBody.isEmpty)
    }

    // MARK: - Exercise videos

    func testEveryYouTubeLinkFormatGivesTheVideoId() {
        let links = [
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://m.youtube.com/watch?v=dQw4w9WgXcQ&t=42s",
            "https://www.youtube.com/watch?t=42&v=dQw4w9WgXcQ",
            "https://youtu.be/dQw4w9WgXcQ?si=abc",
            "https://www.youtube.com/shorts/dQw4w9WgXcQ",
            "https://www.youtube.com/embed/dQw4w9WgXcQ",
            "https://www.youtube.com/live/dQw4w9WgXcQ",
            "HTTPS://WWW.YOUTUBE.COM/WATCH?V=dQw4w9WgXcQ"
        ]
        for link in links {
            XCTAssertEqual(YouTubeVideo.id(from: link), "dQw4w9WgXcQ", link)
        }
        XCTAssertEqual(YouTubeVideo.id(from: "https://youtu.be/a_b-c1d2"), "a_b-c1d2")
    }

    func testOtherLinksHaveNoVideo() {
        XCTAssertNil(YouTubeVideo.id(from: nil))
        XCTAssertNil(YouTubeVideo.id(from: ""))
        XCTAssertNil(YouTubeVideo.id(from: "https://vimeo.com/123456789"))
        XCTAssertNil(YouTubeVideo.id(from: "https://www.youtube.com/channel/abcdefgh"))
        // Too short to be a video id.
        XCTAssertNil(YouTubeVideo.id(from: "https://youtu.be/abc"))
    }

    // The id goes into the player's HTML, so it never carries markup.
    func testTheVideoIdHasOnlySafeCharacters() throws {
        let id = try XCTUnwrap(YouTubeVideo.id(from: #"https://youtu.be/abcdef"><script>alert(1)</script>"#))
        XCTAssertEqual(id, "abcdef")
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        XCTAssertTrue(id.unicodeScalars.allSatisfy(allowed.contains))
    }
}
