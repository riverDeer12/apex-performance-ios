//
//  TrainingFormatTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

/// How sets and exercises of a training are numbered and shown: durations,
/// distances and pace, set numbers with drop sets, superset labels, and the
/// requests a training or a template is saved with.
final class TrainingFormatTests: XCTestCase {

    private func set(_ order: Int, reps: String? = nil, weight: Decimal? = nil, isDropSet: Bool = false,
                     duration: Int? = nil, distance: Int? = nil) -> Training.ExerciseSet {
        Training.ExerciseSet(id: UUID(), order: order, reps: reps, weight: weight, isDropSet: isDropSet,
                             durationSeconds: duration, distanceMeters: distance)
    }

    // MARK: - Duration and pace

    func testDurationIsMinutesAndSecondsOrHours() {
        XCTAssertEqual(SetDuration.text(0), "0:00")
        XCTAssertEqual(SetDuration.text(75), "1:15")
        XCTAssertEqual(SetDuration.text(600), "10:00")
        XCTAssertEqual(SetDuration.text(3725), "1:02:05")
    }

    func testDistanceIsMetresBelowAKilometreOtherwiseKilometresWithACroatianComma() {
        XCTAssertEqual(SetPace.distance(0), "")
        XCTAssertEqual(SetPace.distance(800), "800 m")
        XCTAssertEqual(SetPace.distance(2000), "2 km")
        XCTAssertEqual(SetPace.distance(5250), "5,25 km")
        XCTAssertEqual(SetPace.distance(1234), "1,23 km")
    }

    func testPaceFollowsTheWorkoutsPaceType() {
        // 2 km in 8 minutes: 250 m per minute.
        XCTAssertEqual(SetPace.pace(PaceType.perKm.rawValue, meters: 2000, seconds: 480), "4:00 /km")
        XCTAssertEqual(SetPace.pace(PaceType.per500m.rawValue, meters: 2000, seconds: 480), "2:00 /500 m")
        XCTAssertEqual(SetPace.pace(PaceType.kmh.rawValue, meters: 2000, seconds: 480), "15 km/h")
        // Without a pace type the pace is per kilometre.
        XCTAssertEqual(SetPace.pace(nil, meters: 2000, seconds: 480), "4:00 /km")
    }

    func testPaceNeedsDistanceAndDuration() {
        XCTAssertEqual(SetPace.pace(nil, meters: nil, seconds: 480), "")
        XCTAssertEqual(SetPace.pace(nil, meters: 2000, seconds: nil), "")
        XCTAssertEqual(SetPace.pace(nil, meters: 0, seconds: 480), "")
        XCTAssertEqual(SetPace.speed(nil, metersPerMinute: 0), "")
    }

    func testSetOverADistanceShowsDistanceDurationPaceAndReps() {
        let rowing = set(1, reps: " 2 ", duration: 480, distance: 2000)
        XCTAssertEqual(rowing.distanceText(paceType: PaceType.per500m.rawValue), "2 km · 8:00 · 2:00 /500 m · 2")
        // Without a duration only the distance (and reps) is known.
        XCTAssertEqual(set(1, distance: 800).distanceText(paceType: nil), "800 m")
        XCTAssertNil(set(1, reps: "10", weight: 40).distanceText(paceType: nil))
    }

    // MARK: - Numbers and labels

    func testDropSetsBelongToTheSetBeforeThem() {
        let sets = [set(1), set(2, isDropSet: true), set(3), set(4, isDropSet: true), set(5, isDropSet: true)]
        XCTAssertEqual(sets.setNumbers, [1, nil, 2, nil, nil])
        XCTAssertEqual(sets.mainSetCount, 2)
    }

    func testAFirstSetMarkedAsDropSetStillCountsAsASet() {
        XCTAssertEqual([set(1, isDropSet: true), set(2)].setNumbers, [1, 2])
    }

    func testSupersetExercisesShareANumberWithLetters() {
        XCTAssertEqual(SupersetLabels.labels(linked: [false, false, true, false]), ["1.", "2a", "2b", "3."])
        XCTAssertEqual(SupersetLabels.labels(linked: [false, true, true]), ["1a", "1b", "1c"])
        // The first exercise can't be linked to one before it.
        XCTAssertEqual(SupersetLabels.labels(linked: [true, false]), ["1.", "2."])
        XCTAssertEqual(SupersetLabels.labels(linked: []), [])
    }

    // MARK: - Decoding

    @MainActor
    func testSetsAndExercisesFromAnOlderAPIGetTheirDefaults() throws {
        let json = """
        {"id":"DE300000-0001-4000-8000-000000000001","workoutId":"DE300000-0002-4000-8000-000000000001",
         "workoutName":{"translations":{"HR":"Čučanj","EN":"Squat"}},"order":1,"note":null,
         "sets":[{"id":"DE300000-0003-4000-8000-000000000001","order":1,"reps":"10","weight":60}]}
        """
        let exercise = try APIClient.decoder.decode(Training.Exercise.self, from: Data(json.utf8))
        XCTAssertFalse(exercise.isSupersetWithPrevious)
        XCTAssertNil(exercise.paceType)
        XCTAssertEqual(exercise.workoutName.value(for: "en"), "Squat")
        let set = try XCTUnwrap(exercise.sets.first)
        XCTAssertFalse(set.isDropSet)
        XCTAssertNil(set.durationSeconds)
        XCTAssertNil(set.distanceMeters)
        XCTAssertEqual(set.weight, 60)
    }

    // MARK: - Save requests

    private func training() -> Training {
        let squat = UUID(), bench = UUID()
        return Training(
            id: UUID(), name: "Noge", date: Date(timeIntervalSince1970: 1_800_000_000), note: "Lagano",
            isCompleted: true, completedAt: nil,
            client: Training.Person(id: UUID(), firstName: "Ana", lastName: "Anić"),
            exercises: [
                // Out of order on purpose: requests go by order.
                Training.Exercise(id: UUID(), workoutId: bench, workoutName: LocalizedText(translations: ["HR": "Bench"]),
                                  order: 2, note: nil,
                                  sets: [set(2, reps: "8", weight: 50, isDropSet: true), set(1, reps: "8", weight: 60)],
                                  isSupersetWithPrevious: true),
                Training.Exercise(id: UUID(), workoutId: squat, workoutName: LocalizedText(translations: ["HR": "Čučanj"]),
                                  order: 1, note: "Duboko", sets: [set(1, reps: "10", weight: 80)])
            ]
        )
    }

    func testTrainingSaveRequestKeepsTheOrderAndDoesNotNotifyTheClient() {
        let training = training()
        let session = UUID()
        let request = training.saveRequest(sessionId: session)
        XCTAssertEqual(request.client, training.client.id)
        XCTAssertEqual(request.name, "Noge")
        XCTAssertEqual(request.note, "Lagano")
        XCTAssertTrue(request.isCompleted)
        XCTAssertEqual(request.notifyClient, false)
        XCTAssertEqual(request.sessionId, session)
        XCTAssertEqual(request.exercises.map(\.note), ["Duboko", nil])
        XCTAssertEqual(request.exercises.map(\.isSupersetWithPrevious), [false, true])
        XCTAssertEqual(request.exercises[1].sets.map(\.weight), [60, 50])
        XCTAssertEqual(request.exercises[1].sets.map(\.isDropSet), [false, true])
        // ISO 8601, as the API expects a DateTimeOffset.
        XCTAssertNotNil(ISO8601DateFormatter().date(from: request.date))
    }

    func testTemplateFromATrainingTakesItsExercisesAndNote() {
        let training = training()
        let request = SaveTrainingTemplateRequest(name: "Noge A", training: training)
        XCTAssertEqual(request.name, "Noge A")
        XCTAssertEqual(request.note, "Lagano")
        XCTAssertEqual(request.exercises.map(\.workout),
                       training.exercises.sorted { $0.order < $1.order }.map(\.workoutId))
        XCTAssertEqual(request.exercises[1].sets.map(\.reps), ["8", "8"])
    }

    // MARK: - Personal record values

    private func record(_ type: String, value: Decimal, paceType: String? = nil) -> PersonalRecord {
        PersonalRecord(id: UUID(), clientId: UUID(), workoutId: UUID(),
                       workoutName: LocalizedText(translations: ["HR": "Veslanje"]), trainingId: UUID(),
                       type: type, value: value, weight: 0, reps: nil, achievedAt: .now, paceType: paceType)
    }

    func testRecordValuesAreShownInTheirUnit() {
        XCTAssertEqual(PersonalRecordFormat.value(record("LongestDuration", value: 95)), "1:35")
        XCTAssertEqual(PersonalRecordFormat.value(record("LongestDistance", value: 5250)), "5,25 km")
        XCTAssertEqual(PersonalRecordFormat.value(record("FastestPace", value: 250, paceType: PaceType.per500m.rawValue)),
                       "2:00 /500 m")
        XCTAssertTrue(PersonalRecordFormat.value(record("MaxWeight", value: 80)).hasSuffix(" kg"))
    }
}
