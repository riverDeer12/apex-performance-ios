//
//  ExternalActivityTests.swift
//  ApexPerformanceTests
//

import XCTest
import HealthKit
@testable import ApexPerformance

/// Workouts from other apps: which are the Apex training itself, how they
/// are named and summed for the month.
final class ExternalActivityTests: XCTestCase {
    private let nine = Date(timeIntervalSince1970: 1_780_000_000)

    private func minutes(_ value: Int) -> Date { nine.addingTimeInterval(TimeInterval(value * 60)) }

    func testWorkoutCoveringMoreThanHalfOfATrainingIsTheTraining() {
        let end = minutes(60)
        XCTAssertTrue(ExternalActivity.overlapsTraining(start: nine, end: end, trainingStart: nine, trainingEnd: end))
        XCTAssertTrue(ExternalActivity.overlapsTraining(start: minutes(10), end: minutes(50),
                                                        trainingStart: nine, trainingEnd: end))
        // A run before the training, a walk over its first 20 minutes, exactly half.
        XCTAssertFalse(ExternalActivity.overlapsTraining(start: minutes(-45), end: nine,
                                                         trainingStart: nine, trainingEnd: end))
        XCTAssertFalse(ExternalActivity.overlapsTraining(start: minutes(-30), end: minutes(20),
                                                         trainingStart: nine, trainingEnd: end))
        XCTAssertFalse(ExternalActivity.overlapsTraining(start: minutes(30), end: minutes(90),
                                                         trainingStart: nine, trainingEnd: end))
    }

    func testHealthKitTypesAreNormalized() {
        XCTAssertEqual(AppleHealth.activityType(.running), .running)
        XCTAssertEqual(AppleHealth.activityType(.traditionalStrengthTraining), .strength)
        XCTAssertEqual(AppleHealth.activityType(.highIntensityIntervalTraining), .hiit)
        XCTAssertEqual(AppleHealth.activityType(.curling), .other)
        XCTAssertEqual(ExternalActivityType.stairClimbing.rawValue, "stair_climbing")
    }

    func testDurationText() {
        XCTAssertEqual(ExternalActivity.durationText(45 * 60), "45 min")
        XCTAssertEqual(ExternalActivity.durationText(65 * 60), "1 h 05 min")
        XCTAssertEqual(ExternalActivity.durationText(260 * 60), "4 h 20 min")
    }

    @MainActor
    func testMonthTotals() throws {
        let json = """
        [{"id":"DE300000-0017-4000-8000-000000000001","clientId":"DE300000-0003-4000-8000-000000000001",
          "source":"apple_health","sourceApp":"Garmin Connect","externalId":"A","activityType":"running",
          "startedAt":"2026-12-02T07:00:00Z","endedAt":"2026-12-02T07:45:00Z","durationSeconds":2700,
          "distanceMeters":8200,"activeEnergyKcal":512,"avgHeartRate":150,"maxHeartRate":171,
          "createdAt":"2026-12-02T08:00:00Z"},
         {"id":"DE300000-0017-4000-8000-000000000002","clientId":"DE300000-0003-4000-8000-000000000001",
          "source":"health_connect","sourceApp":null,"externalId":"B","activityType":"kitesurfing",
          "startedAt":"2026-11-20T07:00:00Z","endedAt":"2026-11-20T08:00:00Z","durationSeconds":3600,
          "distanceMeters":null,"activeEnergyKcal":null,"avgHeartRate":null,"maxHeartRate":null,
          "createdAt":"2026-11-20T08:00:00Z"}]
        """
        let activities = try APIClient.decoder.decode([ExternalActivity].self, from: Data(json.utf8))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let totals = ExternalActivity.monthTotals(activities, in: activities[0].startedAt, calendar: calendar)
        XCTAssertEqual(totals.count, 1)
        XCTAssertEqual(totals.seconds, 2700)
        XCTAssertEqual(activities[1].sourceName, "Health Connect")
        XCTAssertEqual(activities[1].systemImage, ExternalActivityType.other.systemImage)
        withAppLanguage("hr") {
            XCTAssertTrue(activities[0].summary.hasPrefix("45 min · 8,2 km · 512 kcal"), activities[0].summary)
        }
    }
}
