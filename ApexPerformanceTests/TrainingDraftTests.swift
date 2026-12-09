//
//  TrainingDraftTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

/// The training form's exercises and sets while the coach types them:
/// adding sets and drop sets, the quick buttons, limits and what is saved.
final class TrainingDraftTests: XCTestCase {

    private func draft(_ sets: [(reps: String, weight: String, isDropSet: Bool)]) -> ExerciseDraft {
        var draft = ExerciseDraft()
        draft.workoutId = UUID()
        draft.sets = sets.map { values in
            var set = SetDraft()
            set.reps = values.reps
            set.weight = values.weight
            set.isDropSet = values.isDropSet
            return set
        }
        return draft
    }

    // MARK: - Sets

    func testANewExerciseStartsWithOneEmptySetAndNeedsAWorkout() {
        var exercise = ExerciseDraft()
        XCTAssertEqual(exercise.sets.count, 1)
        XCTAssertFalse(exercise.isValid)
        XCTAssertNil(exercise.request)
        exercise.workoutId = UUID()
        XCTAssertTrue(exercise.isValid)
    }

    func testANewSetCopiesTheLastSetThatIsNotADropSet() {
        var exercise = draft([("10", "60", false), ("10", "50", true)])
        exercise.addSet()
        XCTAssertEqual(exercise.sets.count, 3)
        XCTAssertEqual(exercise.sets[2].reps, "10")
        XCTAssertEqual(exercise.sets[2].weightValue, 60)
        XCTAssertFalse(exercise.sets[2].isDropSet)
    }

    func testNoMoreThanFiftySets() {
        var exercise = draft(Array(repeating: (reps: "5", weight: "20", isDropSet: false), count: ExerciseDraft.maxSets))
        exercise.addSet()
        exercise.addDropSet(after: 0)
        XCTAssertEqual(exercise.sets.count, ExerciseDraft.maxSets)
    }

    func testDropSetHasAboutAFifthLessWeightRoundedToHalfAKilo() {
        var exercise = draft([("8", "72,5", false), ("8", "40", false)])
        exercise.addDropSet(after: 0)
        XCTAssertEqual(exercise.sets.count, 3)
        XCTAssertTrue(exercise.sets[1].isDropSet)
        XCTAssertEqual(exercise.sets[1].reps, "8")
        XCTAssertEqual(exercise.sets[1].weightValue, 58)

        // After the set's drop sets, lighter than the last of them.
        exercise.addDropSet(after: 0)
        XCTAssertEqual(exercise.sets.map(\.isDropSet), [false, true, true, false])
        // 58 × 0.8 = 46.4, rounded to half a kilogram.
        XCTAssertEqual(exercise.sets[2].weightValue, Decimal(string: "46.5"))
        XCTAssertEqual(exercise.setNumbers, [1, nil, nil, 2])
    }

    func testAnUnknownIndexAddsNoDropSet() {
        var exercise = draft([("8", "40", false)])
        exercise.addDropSet(after: 5)
        XCTAssertEqual(exercise.sets.count, 1)
    }

    func testRemovingTheFirstSetMakesTheNextOneANormalSet() {
        var exercise = draft([("8", "60", false), ("8", "50", true), ("8", "60", false)])
        exercise.removeSets(atOffsets: IndexSet(integer: 0))
        XCTAssertEqual(exercise.sets.map(\.isDropSet), [false, false])
    }

    // MARK: - Quick buttons

    func testPlusOneRepGoesUpToAHundred() {
        var exercise = draft([("8", "", false)])
        exercise.addRepToLastSet()
        XCTAssertEqual(exercise.sets[0].reps, "9")

        exercise.sets[0].reps = ""
        XCTAssertTrue(exercise.canAddRepToLastSet)
        exercise.addRepToLastSet()
        XCTAssertEqual(exercise.sets[0].reps, "1")

        exercise.sets[0].reps = "100"
        XCTAssertFalse(exercise.canAddRepToLastSet)
        // Not a single number, e.g. "8-10" or "max".
        exercise.sets[0].reps = "8-10"
        XCTAssertFalse(exercise.canAddRepToLastSet)
    }

    func testPlusTwoAndAHalfKilosUpTo300() {
        var exercise = draft([("8", "40", false)])
        exercise.addWeightToLastSet()
        XCTAssertEqual(exercise.sets[0].weightValue, Decimal(string: "42.5"))

        exercise.sets[0].weight = "298"
        XCTAssertFalse(exercise.canAddWeightToLastSet)
        exercise.sets[0].weight = "abc"
        XCTAssertFalse(exercise.canAddWeightToLastSet)
    }

    // MARK: - Values and limits

    func testWeightAcceptsCommaAndDot() {
        var set = SetDraft()
        set.weight = "40,5"
        XCTAssertEqual(set.weightValue, Decimal(string: "40.5"))
        set.weight = " 40.5 "
        XCTAssertEqual(set.weightValue, Decimal(string: "40.5"))
        set.weight = ""
        XCTAssertNil(set.weightValue)
        XCTAssertTrue(set.isWeightValid)
    }

    func testWeightMustBeANumberUpTo9999() {
        var set = SetDraft()
        set.weight = "10000"
        XCTAssertFalse(set.isWeightValid)
        set.weight = "-5"
        XCTAssertFalse(set.isWeightValid)
        set.weight = "kg"
        XCTAssertFalse(set.isValid)
    }

    func testDistanceIsWholeMetresUpTo500Km() {
        var set = SetDraft()
        set.distance = "2000"
        XCTAssertEqual(set.distanceMeters, 2000)
        XCTAssertTrue(set.isDistanceValid)
        set.distance = "500001"
        XCTAssertFalse(set.isDistanceValid)
        set.distance = "0"
        XCTAssertNil(set.distanceMeters)
        XCTAssertFalse(set.isDistanceValid)
        set.distance = "1,5"
        XCTAssertFalse(set.isDistanceValid)
    }

    func testRepsAreAtMostFiftyCharacters() {
        var set = SetDraft()
        set.reps = String(repeating: "1", count: 51)
        XCTAssertFalse(set.isValid)
    }

    func testExerciseNoteIsAtMost500Characters() {
        var exercise = draft([("8", "40", false)])
        exercise.note = String(repeating: "a", count: 501)
        XCTAssertFalse(exercise.isValid)
    }

    // MARK: - Saving

    func testEmptySetsAreNotSavedAndNotesAreTrimmed() throws {
        var exercise = draft([("8", "40", false), ("", "", false), ("  ", " ", true)])
        exercise.note = "  Polako  "
        exercise.isSupersetWithPrevious = true
        let request = try XCTUnwrap(exercise.request)
        XCTAssertEqual(request.sets.count, 1)
        XCTAssertEqual(request.sets[0].reps, "8")
        XCTAssertEqual(request.sets[0].weight, 40)
        XCTAssertEqual(request.note, "Polako")
        XCTAssertTrue(request.isSupersetWithPrevious)

        exercise.note = "   "
        XCTAssertNil(exercise.request?.note)
    }

    func testASetWithOnlyADistanceOrADurationIsSaved() {
        var distance = SetDraft()
        distance.distance = "800"
        XCTAssertEqual(distance.request?.distanceMeters, 800)
        XCTAssertNil(distance.request?.reps)

        var timed = SetDraft()
        timed.durationSeconds = 45
        XCTAssertEqual(timed.request?.durationSeconds, 45)
    }

    func testASavedExerciseOpensWithItsSetsInOrder() {
        let saved = Training.Exercise(
            id: UUID(), workoutId: UUID(), workoutName: LocalizedText(translations: ["HR": "Veslanje"]), order: 1,
            note: "Ravnomjerno",
            sets: [
                Training.ExerciseSet(id: UUID(), order: 2, reps: nil, weight: nil, durationSeconds: 480, distanceMeters: 2000),
                Training.ExerciseSet(id: UUID(), order: 1, reps: "1", weight: 12.5)
            ],
            isSupersetWithPrevious: true, paceType: PaceType.per500m.rawValue
        )
        let draft = ExerciseDraft(saved)
        XCTAssertEqual(draft.workoutId, saved.workoutId)
        XCTAssertEqual(draft.note, "Ravnomjerno")
        XCTAssertTrue(draft.isSupersetWithPrevious)
        XCTAssertEqual(draft.savedPaceType, PaceType.per500m.rawValue)
        XCTAssertEqual(draft.sets.map(\.reps), ["1", ""])
        XCTAssertEqual(draft.sets[0].weightValue, Decimal(string: "12.5"))
        XCTAssertEqual(draft.sets[1].distance, "2000")
        XCTAssertEqual(draft.sets[1].durationSeconds, 480)
    }
}
