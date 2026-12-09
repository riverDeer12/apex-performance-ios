//
//  TrainingRecordsTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

/// New records of a training (sets heavier than any earlier set of the same
/// exercise), the best weight of every exercise and the records history
/// grouped by exercise.
final class TrainingRecordsTests: XCTestCase {

    private let client = Training.Person(id: UUID(), firstName: "Ana", lastName: "Anić")
    private let bench = UUID()
    private let curl = UUID()
    private let day: TimeInterval = 86_400
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func set(_ order: Int, _ weight: Decimal?, reps: String = "8", isDropSet: Bool = false) -> Training.ExerciseSet {
        Training.ExerciseSet(id: UUID(), order: order, reps: reps, weight: weight, isDropSet: isDropSet)
    }

    private func exercise(_ workoutId: UUID, order: Int = 1, name: String = "Bench press",
                          _ sets: [Training.ExerciseSet]) -> Training.Exercise {
        Training.Exercise(id: UUID(), workoutId: workoutId, workoutName: LocalizedText(translations: ["HR": name]),
                          order: order, note: nil, sets: sets)
    }

    private func training(daysAgo: Double, completed: Bool = true, startedAt: Date? = nil,
                          client: Training.Person? = nil, _ exercises: [Training.Exercise]) -> Training {
        Training(id: UUID(), name: "Gornji dio", date: start.addingTimeInterval(-daysAgo * day), note: nil,
                 isCompleted: completed, completedAt: nil, client: client ?? self.client, exercises: exercises,
                 startedAt: startedAt)
    }

    // MARK: - New records

    func testHeaviestSetAboveTheEarlierBestIsTheRecord() {
        let earlier = training(daysAgo: 7, [exercise(bench, [set(1, 70), set(2, 67.5)])])
        let today = training(daysAgo: 0, [exercise(bench, [set(1, 72.5), set(2, 75), set(3, 80, isDropSet: true)])])

        let records = TrainingRecords.newRecords(in: today, history: [earlier, today])
        XCTAssertEqual(records.count, 1)
        // Drop sets don't count, only the heaviest normal set.
        XCTAssertEqual(records.first?.weight, 75)
        XCTAssertEqual(records.first?.setId, today.exercises[0].sets[1].id)
        XCTAssertEqual(records.first?.name, "Bench press")
    }

    func testAnExerciseDoneForTheFirstTimeIsNoRecord() {
        let earlier = training(daysAgo: 7, [exercise(bench, [set(1, 70)])])
        let today = training(daysAgo: 0, [exercise(curl, name: "Biceps curl", [set(1, 20)])])
        XCTAssertTrue(TrainingRecords.newRecords(in: today, history: [earlier]).isEmpty)
    }

    func testEqualWeightIsNoRecord() {
        let earlier = training(daysAgo: 7, [exercise(bench, [set(1, 70)])])
        let today = training(daysAgo: 0, [exercise(bench, [set(1, 70)])])
        XCTAssertTrue(TrainingRecords.newRecords(in: today, history: [earlier]).isEmpty)
    }

    func testOnlyEarlierDoneTrainingsOfTheSameClientCount() {
        let other = Training.Person(id: UUID(), firstName: "Marko", lastName: "Marić")
        let history = [
            training(daysAgo: 7, [exercise(bench, [set(1, 60)])]),
            // Planned, not started: not done yet.
            training(daysAgo: 3, completed: false, [exercise(bench, [set(1, 100)])]),
            // Another client's training.
            training(daysAgo: 3, client: other, [exercise(bench, [set(1, 100)])]),
            // Later than this training.
            training(daysAgo: -2, [exercise(bench, [set(1, 100)])])
        ]
        let today = training(daysAgo: 0, [exercise(bench, [set(1, 65)])])
        XCTAssertEqual(TrainingRecords.newRecords(in: today, history: history).map(\.weight), [65])
    }

    func testAStartedTrainingCountsAsDone() {
        let started = training(daysAgo: 3, completed: false, startedAt: start.addingTimeInterval(-3 * day),
                               [exercise(bench, [set(1, 90)])])
        let today = training(daysAgo: 0, [exercise(bench, [set(1, 85)])])
        XCTAssertTrue(TrainingRecords.newRecords(in: today, history: [started]).isEmpty)
    }

    func testTheSameExerciseLaterInTheTrainingNeedsMore() {
        let earlier = training(daysAgo: 7, [exercise(bench, [set(1, 70)])])
        let today = training(daysAgo: 0, [exercise(bench, order: 1, [set(1, 75)]),
                                          exercise(bench, order: 2, [set(1, 75)])])
        XCTAssertEqual(TrainingRecords.newRecords(in: today, history: [earlier]).count, 1)
    }

    // MARK: - Bests

    func testBestsTakeTheHeaviestNormalSetOfDoneTrainings() {
        let trainings = [
            training(daysAgo: 10, [exercise(bench, [set(1, 70)]), exercise(curl, order: 2, name: "Biceps curl", [set(1, 20)])]),
            training(daysAgo: 5, [exercise(bench, [set(1, 72.5), set(2, 90, isDropSet: true)])]),
            training(daysAgo: 1, completed: false, [exercise(bench, [set(1, 120)])])
        ]
        let bests = TrainingRecords.bests(in: trainings)
        XCTAssertEqual(bests.count, 2)
        // The latest records first.
        XCTAssertEqual(bests.map(\.workoutId), [bench, curl])
        XCTAssertEqual(bests.first?.weight, 72.5)
        XCTAssertEqual(bests.first?.date, trainings[1].date)
    }

    func testSetsWithoutWeightAreNotBests() {
        let trainings = [training(daysAgo: 1, [exercise(bench, [set(1, nil), set(2, 0)])])]
        XCTAssertTrue(TrainingRecords.bests(in: trainings).isEmpty)
    }

    // MARK: - Records history

    private func record(_ workoutId: UUID, _ type: String, _ value: Decimal, daysAgo: Double) -> PersonalRecord {
        PersonalRecord(id: UUID(), clientId: client.id, workoutId: workoutId,
                       workoutName: LocalizedText(translations: ["HR": workoutId == bench ? "Bench press" : "Biceps curl"]),
                       trainingId: UUID(), type: type, value: value, weight: value, reps: 5,
                       achievedAt: Date.now.addingTimeInterval(-daysAgo * day))
    }

    func testRecordsAreGroupedByExerciseWithTheNewestOfEachType() {
        let records = [
            record(bench, "MaxWeight", 70, daysAgo: 60),
            record(bench, "MaxWeight", 75, daysAgo: 3),
            record(bench, "EstimatedOneRepMax", 85, daysAgo: 3),
            record(curl, "MaxWeight", 20, daysAgo: 30)
        ]
        let groups = ExerciseRecords.group(records)
        XCTAssertEqual(groups.map(\.workoutId), [bench, curl])

        let benchRecords = groups[0]
        XCTAssertEqual(benchRecords.maxWeight?.value, 75)
        XCTAssertEqual(benchRecords.oneRepMax?.value, 85)
        XCTAssertNil(benchRecords.longestDuration)
        XCTAssertEqual(benchRecords.history.count, 3)
        XCTAssertTrue(benchRecords.isRecent)
        // Older than two weeks: not marked as new.
        XCTAssertFalse(groups[1].isRecent)
    }

    func testRecordTypes() {
        XCTAssertTrue(record(bench, "MaxWeight", 1, daysAgo: 0).isMaxWeight)
        XCTAssertTrue(record(bench, "EstimatedOneRepMax", 1, daysAgo: 0).isOneRepMax)
        XCTAssertTrue(record(bench, "LongestDuration", 1, daysAgo: 0).isLongestDuration)
        XCTAssertTrue(record(bench, "LongestDistance", 1, daysAgo: 0).isLongestDistance)
        XCTAssertTrue(record(bench, "FastestPace", 1, daysAgo: 0).isFastestPace)
        XCTAssertFalse(record(bench, "Unknown", 1, daysAgo: 0).isMaxWeight)
    }
}
