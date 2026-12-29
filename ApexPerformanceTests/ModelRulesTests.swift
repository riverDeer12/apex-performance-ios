//
//  ModelRulesTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

/// Rules kept in the app's models: plans and the workout library, workout
/// names in several languages, appointment states, goals, chat and the
/// cooperation rules.
final class ModelRulesTests: XCTestCase {

    // MARK: - Plans and the workout library

    private func type(_ hr: String, _ en: String) -> WorkoutType {
        WorkoutType(id: UUID(), name: LocalizedText(translations: ["HR": hr, "EN": en]))
    }

    private func workout(_ name: String, types: [WorkoutType], category: String? = nil,
                         description: String = "") -> Workout {
        Workout(id: UUID(), name: LocalizedText(translations: ["HR": name, "EN": name]),
                description: LocalizedText(translations: ["HR": description]),
                thumbnailUrl: nil, videoUrl: nil, workoutTypes: types, muscles: nil, category: category)
    }

    func testTheLibraryDependsOnThePlan() {
        let stretch = workout("Istezanje stražnje lože", types: [type("Istezanje", "Stretching")])
        let squat = workout("Čučanj", types: [type("Snaga", "Strength")])

        let privateCoaching = WorkoutLibraryAccess(plan: ClientPlan.privateCoaching.rawValue)
        XCTAssertTrue(privateCoaching.allows(stretch))
        XCTAssertFalse(privateCoaching.allows(squat))

        let online = WorkoutLibraryAccess(plan: ClientPlan.onlineCoaching.rawValue)
        XCTAssertTrue(online.allows(stretch))
        XCTAssertTrue(online.allows(squat))

        for plan in [ClientPlan.membership.rawValue, nil, "Unknown"] {
            XCTAssertFalse(WorkoutLibraryAccess(plan: plan).allows(stretch), "\(plan ?? "nil")")
        }
    }

    func testMobilityIsFoundInAnyLanguageOfTheType() {
        XCTAssertTrue(Workout.isMobilityOrStretching(type("Mobilnost", "Mobility")))
        XCTAssertTrue(Workout.isMobilityOrStretching(WorkoutType(id: UUID(), name: LocalizedText(translations: ["DE": "Dehnung und Flexibilität"]))))
        XCTAssertTrue(Workout.isMobilityOrStretching(WorkoutType(id: UUID(), name: LocalizedText(translations: ["IT": "Allungamento"]))))
        XCTAssertFalse(Workout.isMobilityOrStretching(type("Kondicija", "Conditioning")))
    }

    func testCategoryComesFromTheAPIOrFromTheTypes() {
        XCTAssertEqual(workout("A", types: [], category: "MobilityFlexibility").workoutCategory, .mobilityFlexibility)
        XCTAssertEqual(workout("A", types: [type("Istezanje", "Stretching")]).workoutCategory, .mobilityFlexibility)
        XCTAssertEqual(workout("A", types: [type("Snaga", "Strength")]).workoutCategory, .strengthConditioning)
        XCTAssertEqual(workout("A", types: [], category: "Unknown").workoutCategory, .strengthConditioning)
    }

    func testSearchLooksInNamesDescriptionsAndTypesOfEveryLanguage() {
        let squat = workout("Čučanj", types: [type("Snaga", "Strength")], description: "Stražnji čučanj sa šipkom")
        XCTAssertTrue(squat.matches(""))
        XCTAssertTrue(squat.matches("  čučanj "))
        XCTAssertTrue(squat.matches("šipkom"))
        XCTAssertTrue(squat.matches("strength"))
        XCTAssertFalse(squat.matches("plank"))
    }

    func testPlanTitles() {
        XCTAssertNotNil(ClientPlan.title(for: "OnlineCoaching"))
        XCTAssertNil(ClientPlan.title(for: "Unknown"))
        XCTAssertNil(ClientPlan.title(for: nil))
        XCTAssertEqual(ClientPlan.membership.localizedTitle, String(localized: "plan_membership"))
    }

    // MARK: - Names in several languages

    @MainActor
    func testLocalizedTextDecodesEveryShapeTheAPISends() throws {
        struct Holder: Decodable { let name: LocalizedText }
        func decode(_ json: String) throws -> LocalizedText {
            try APIClient.decoder.decode(Holder.self, from: Data(json.utf8)).name
        }
        XCTAssertEqual(try decode(#"{"name":{"translations":{"HR":"Čučanj","EN":"Squat"}}}"#).translations,
                       ["HR": "Čučanj", "EN": "Squat"])
        // Nested workout types come as the persisted JSON string.
        XCTAssertEqual(try decode(#"{"name":"{\"HR\":\"Snaga\",\"EN\":\"Strength\"}"}"#).translations,
                       ["HR": "Snaga", "EN": "Strength"])
        // A plain name is Croatian.
        XCTAssertEqual(try decode(#"{"name":"Plank"}"#).translations, ["HR": "Plank"])
        XCTAssertEqual(try decode(#"{"name":{"translations":null}}"#).translations, [:])
        XCTAssertEqual(try decode(#"{"name":5}"#).translations, [:])
    }

    func testLocalizedTextValueIgnoresCaseAndEmptyTexts() {
        let text = LocalizedText(translations: ["HR": "Čučanj", "EN": "", "de": "Kniebeuge"])
        XCTAssertEqual(text.value(for: "hr"), "Čučanj")
        XCTAssertEqual(text.value(for: "DE"), "Kniebeuge")
        XCTAssertNil(text.value(for: "en"))
    }

    func testNamesFallBackToEnglishOrCroatian() {
        let both = LocalizedText(translations: ["HR": "Čučanj", "EN": "Squat"])
        // Names are written in Croatian and English: other languages get English.
        XCTAssertEqual(both.localized, AppLanguage.current == "hr" ? "Čučanj" : "Squat")
        XCTAssertEqual(LocalizedText(translations: ["HR": "Čučanj"]).localized, "Čučanj")
        // Without Croatian or English, any text there is.
        XCTAssertEqual(LocalizedText(translations: ["IT": "Accosciata"]).localized, "Accosciata")
        XCTAssertEqual(LocalizedText(translations: [:]).localized, "")
    }

    func testEncodedTextIsTheTranslationsObject() throws {
        let data = try JSONEncoder().encode(LocalizedText(translations: ["HR": "Plank"]))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["translations"] as? [String: String], ["HR": "Plank"])
    }

    // MARK: - People

    func testClientFullName() {
        XCTAssertEqual(Client(id: UUID(), firstName: "Ana", lastName: "Anić", credits: 1).fullName, "Ana Anić")
    }

    func testCoachNameWithMissingParts() {
        XCTAssertEqual(Coach(id: UUID(), firstName: "Luka", lastName: nil, email: nil, phone: nil).fullName, "Luka")
        XCTAssertEqual(Coach(id: UUID(), firstName: " ", lastName: nil, email: nil, phone: nil).fullName,
                       String(localized: "unknown_coach"))
    }

    func testOnlyClientsAndCoachesHaveAPhoneOnTheirProfile() {
        XCTAssertTrue(Profile.previewClient.hasPhone)
        XCTAssertTrue(Profile.previewClient.hasPersonalData)
        XCTAssertFalse(Profile.previewSuperAdmin.hasPhone)
        XCTAssertFalse(Profile.previewSuperAdmin.hasPersonalData)
    }

    // MARK: - Appointments

    private func appointment(_ status: String, startsIn hours: Double) -> Appointment {
        let start = Date.now.addingTimeInterval(hours * 3600)
        return Appointment(id: UUID(), startTime: start, endTime: start.addingTimeInterval(3600),
                           timeSlot: TimeSlot(id: UUID()),
                           status: AppointmentStatus(id: UUID(), name: status, description: ""), clients: [])
    }

    func testApprovedUpcomingAppointmentIsActivePastOneIsCompleted() {
        XCTAssertTrue(appointment("Approved", startsIn: 2).isActive)
        XCTAssertFalse(appointment("Approved", startsIn: 2).isCompleted)
        XCTAssertTrue(appointment("Approved", startsIn: -2).isCompleted)
        XCTAssertFalse(appointment("Pending", startsIn: 2).isActive)
        XCTAssertFalse(appointment("Pending", startsIn: -2).isCompleted)
        XCTAssertFalse(appointment("Cancelled", startsIn: -2).isCompleted)
    }

    func testABookedAppointmentIsShownAsARequest() {
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        let booked = MyAppointmentRequest(appointment: appointment("InProgress", startsIn: -0.5),
                                          createdAt: created, updatedAt: created)
        let request = SentAppointmentRequest(newAppointment: booked)
        XCTAssertEqual(request.id, booked.appointment.id)
        XCTAssertEqual(request.type.name, SentAppointmentRequest.newAppointmentTypeName)
        // An appointment in progress was approved.
        XCTAssertEqual(request.status.name, "Approved")
        XCTAssertEqual(request.comment, "")

        let pending = MyAppointmentRequest(appointment: appointment("Pending", startsIn: 24), createdAt: created,
                                           updatedAt: created)
        XCTAssertEqual(SentAppointmentRequest(newAppointment: pending).status.name, "Pending")
    }

    // MARK: - Goals, reviews and measurements

    func testGoalIsEmptyOnlyWithoutAnyText() {
        XCTAssertTrue(ClientGoal().isEmpty)
        XCTAssertTrue(ClientGoal(goal: "", focus: "").isEmpty)
        XCTAssertFalse(ClientGoal(focus: "Tehnika").isEmpty)
        XCTAssertFalse(ClientGoal(nextAssessmentDate: .now).isEmpty)
    }

    func testGoalSendsOnlyEditableFieldsWithAnISODate() throws {
        let goal = ClientGoal(goal: "Jača leđa", currentBlock: nil, focus: "Tehnika", nextAssessment: "FMS",
                              nextAssessmentDate: Date(timeIntervalSince1970: 1_800_000_000), updatedAt: .now)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(goal)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["goal", "currentBlock", "focus", "nextAssessment", "nextAssessmentDate"])
        XCTAssertEqual(json["goal"] as? String, "Jača leđa")
        XCTAssertTrue(json["currentBlock"] is NSNull)
        XCTAssertEqual(json["nextAssessmentDate"] as? String, "2027-01-15T08:00:00Z")
    }

    func testMonthlyReviewMonthIsItsFirstDay() {
        let review = MonthlyReview(id: UUID(), clientId: UUID(), year: 2026, month: 11, content: "Bravo",
                                   updatedAt: .now)
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: review.monthDate)
        XCTAssertEqual([parts.year, parts.month, parts.day], [2026, 11, 1])
    }

    func testEveryMeasurementWheelStartsInsideItsRange() {
        for key in ["height", "weight", "shoulders", "chest", "upper_arm", "waist", "thigh", "calves", "glutes"] {
            let wheel = BodyMeasurement.wheel(for: key)
            let start = NSDecimalNumber(decimal: wheel.start).intValue
            XCTAssertTrue(wheel.range.contains(start), key)
            XCTAssertGreaterThan(wheel.range.lowerBound, 0, key)
        }
        XCTAssertEqual(BodyMeasurement.wheel(for: "unknown").range, 0...300)
    }

    // MARK: - Chat

    private func participant(_ name: String) -> ChatParticipant {
        ChatParticipant(id: UUID(), userId: UUID(), fullName: name)
    }

    func testTheOtherParticipantIsTheClientForTheCoachAndTheCoachForTheClient() {
        let coach = participant("Luka Marić"), client = participant("Ana Anić")
        var conversation = ChatConversation(id: UUID(), coach: coach, client: client, isEnabled: true,
                                            isBlockedByClient: nil, lastMessageAt: nil, lastMessage: nil,
                                            unreadCount: 0)
        XCTAssertEqual(conversation.otherParticipant(for: coach.userId), client)
        XCTAssertEqual(conversation.otherParticipant(for: client.userId), coach)
        XCTAssertFalse(conversation.isBlocked)
        conversation.isBlockedByClient = true
        XCTAssertTrue(conversation.isBlocked)
    }

    func testMessageKinds() {
        func message(_ content: String?, type: String? = nil, attachment: ChatAttachment? = nil) -> ChatMessage {
            ChatMessage(id: UUID(), conversationId: UUID(), senderUserId: UUID(), content: content, createdAt: .now,
                        readAt: nil, type: type, attachment: attachment)
        }
        let gif = ChatAttachment(id: UUID(), contentType: "image/gif", width: 10, height: 10)
        XCTAssertTrue(message(nil, type: "image", attachment: gif).isImage)
        XCTAssertTrue(gif.isGIF)
        // An image message without its attachment can't be shown as a picture.
        XCTAssertFalse(message(nil, type: "image").isImage)
        XCTAssertTrue(message(nil, type: "workout").isWorkout)
        XCTAssertNil(message("").text)
        XCTAssertNil(message(nil).text)
        XCTAssertEqual(message("Bok!").text, "Bok!")
    }

    // MARK: - Cooperation rules

    @MainActor
    func testRulesNeedAcceptanceWhenRequiredAndNotAccepted() throws {
        func rules(required: Bool, accepted: Bool, urls: String = "null") throws -> CooperationRules {
            let json = """
            {"document":"rules","version":"2","documentUrl":"https://example.com/hr.pdf","isRequired":\(required),
             "isAccepted":\(accepted),"acceptedVersion":null,"acceptedAt":null,"documentUrls":\(urls)}
            """
            return try APIClient.decoder.decode(CooperationRules.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try rules(required: true, accepted: false).needsAcceptance)
        XCTAssertFalse(try rules(required: true, accepted: true).needsAcceptance)
        XCTAssertFalse(try rules(required: false, accepted: false).needsAcceptance)

        // The PDF in the app's language, the Croatian one without a translation.
        XCTAssertEqual(try rules(required: true, accepted: false).localizedDocumentURL?.absoluteString,
                       "https://example.com/hr.pdf")
        let all = #"{"hr":"https://example.com/hr.pdf","en":"https://example.com/en.pdf","it":"https://example.com/it.pdf","de":"https://example.com/de.pdf"}"#
        XCTAssertEqual(try rules(required: true, accepted: false, urls: all).localizedDocumentURL?.absoluteString,
                       "https://example.com/\(AppLanguage.current).pdf")
    }

    // MARK: - Used-up package

    func testOnlyIsLockedTrueLocksTheClient() throws {
        func status(_ json: String) throws -> ClientLockStatus {
            try APIClient.decoder.decode(ClientLockStatus.self, from: Data(json.utf8))
        }

        XCTAssertTrue(try status(#"{"credits":0,"plan":"PrivateCoaching","isLocked":true}"#).locks)
        XCTAssertFalse(try status(#"{"credits":0,"plan":"PrivateCoaching","isLocked":false}"#).locks)
        // An API without the field leaves the app open.
        XCTAssertFalse(try status(#"{"credits":0,"plan":"PrivateCoaching"}"#).locks)
    }

    // MARK: - Credit taken by a new training (API since 29.12.2026)

    func testCreditOfANewTrainingIsDecoded() throws {
        struct Answer: Decodable { let credit: Training.Credit? }
        let answer = try APIClient.decoder.decode(Answer.self,
            from: Data(#"{"credit":{"outcome":"Taken","creditsLeft":4}}"#.utf8))
        XCTAssertEqual(answer.credit, Training.Credit(outcome: "Taken", creditsLeft: 4))
        let older = try APIClient.decoder.decode(Answer.self, from: Data("{}".utf8))
        XCTAssertNil(older.credit)
    }

    func testCreditSentenceIsSaidOnlyWhenCreditsAreUsed() {
        for outcome in ["Taken", "AppointmentCharged", "AlreadyTakenToday", "NoCredits"] {
            XCTAssertNotNil(TrainingCreditNotices.sentence(Training.Credit(outcome: outcome, creditsLeft: 3)), outcome)
        }
        XCTAssertNil(TrainingCreditNotices.sentence(Training.Credit(outcome: "NotUsed")))
        XCTAssertNil(TrainingCreditNotices.sentence(Training.Credit(outcome: "Unknown")))
        XCTAssertTrue(TrainingCreditNotices.sentence(Training.Credit(outcome: "Taken", creditsLeft: 7))!.contains("7"))
    }

    func testSessionGetsOneNoticeWithALinePerClient() throws {
        let one = try XCTUnwrap(TrainingCreditNotices.notice([("Ana Horvat", Training.Credit(outcome: "Taken", creditsLeft: 4))]))
        XCTAssertFalse(one.text.contains("Ana Horvat"))
        XCTAssertFalse(one.isWarning)

        let session = try XCTUnwrap(TrainingCreditNotices.notice([
            ("Ana Horvat", Training.Credit(outcome: "Taken", creditsLeft: 4)),
            ("Marko Kos", Training.Credit(outcome: "NoCredits", creditsLeft: 0)),
            ("Iva Jurić", Training.Credit(outcome: "NotUsed")),
        ]))
        XCTAssertEqual(session.text.components(separatedBy: "\n").count, 2)
        XCTAssertTrue(session.text.hasPrefix("Ana Horvat: "))
        XCTAssertTrue(session.isWarning)

        XCTAssertNil(TrainingCreditNotices.notice([("Iva Jurić", Training.Credit(outcome: "NotUsed"))]))
    }
}
