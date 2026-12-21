//
//  TrainingsCalendarTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

/// The month calendar of a coach in their own client profile and the trainings import.
final class TrainingsCalendarTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "Europe/Zagreb")!
        calendar.locale = Locale(identifier: "hr")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testDecember2026StartsOnTuesdayAndHasFiveWeeks() {
        let weeks = TrainingCalendar.weeks(of: date(2026, 12, 21), calendar: calendar)

        XCTAssertEqual(weeks.count, 5)
        XCTAssertTrue(weeks.allSatisfy { $0.count == 7 })
        XCTAssertNil(weeks[0][0])
        XCTAssertEqual(calendar.component(.day, from: weeks[0][1]!), 1)
        XCTAssertEqual(calendar.component(.day, from: weeks[4][3]!), 31)
        XCTAssertNil(weeks[4][4])
        XCTAssertEqual(weeks.flatMap { $0 }.compactMap { $0 }.count, 31)
    }

    func testMonthStartingOnMondayHasNoEmptyDaysBefore() {
        // 1 June 2026 is a Monday.
        let weeks = TrainingCalendar.weeks(of: date(2026, 6, 15), calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: weeks[0][0]!), 1)
        XCTAssertEqual(weeks.count, 5)
    }

    func testWeekdaysStartOnMonday() {
        var english = calendar
        english.locale = Locale(identifier: "en")
        XCTAssertEqual(TrainingCalendar.weekdaySymbols(calendar: english), ["M", "T", "W", "T", "F", "S", "S"])
    }

    func testEntriesAreGroupedByDayInTimeOrder() {
        let items = [date(2026, 12, 20, hour: 18), date(2026, 12, 20, hour: 7), date(2026, 12, 21, hour: 9)]
        let byDay = TrainingCalendar.byDay(items, date: { $0 }, calendar: calendar)

        XCTAssertEqual(byDay.count, 2)
        XCTAssertEqual(byDay[calendar.startOfDay(for: date(2026, 12, 20))], [date(2026, 12, 20, hour: 7), date(2026, 12, 20, hour: 18)])
    }

    func testFileKinds() {
        XCTAssertEqual(TrainingImport.kind(of: "Treninzi.XLSX"), .excel)
        XCTAssertEqual(TrainingImport.kind(of: "treninzi.csv"), .csv)
        XCTAssertEqual(TrainingImport.kind(of: "Treninzi.numbers"), .numbers)
        XCTAssertEqual(TrainingImport.kind(of: "treninzi.xls"), .unsupported)
    }

    func testImportResultDecodes() throws {
        let json = """
        {"createdTrainingsCount":2,"skippedTrainingsCount":1,
         "issues":[{"rowNumber":7,"training":"Snaga","exercise":"Mrtvo dizanje","reason":"Vježba ne postoji u katalogu vježbi."}]}
        """
        let result = try APIClient.decoder.decode(TrainingImportResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.createdTrainingsCount, 2)
        XCTAssertEqual(result.issues.first?.rowNumber, 7)
    }

    func testFileErrorMessageLosesItsCode() {
        let error = ApiError.validation(ApiErrorResponse(statusCode: 400, message: "One or more errors occurred!",
                                                         errors: ["generalErrors": ["1001 Nedostaju stupci: Trening."]]))
        XCTAssertEqual(TrainingImport.message(of: error), "Nedostaju stupci: Trening.")
        XCTAssertNil(TrainingImport.message(of: ApiError.server(message: "x")))
    }

    func testProfileFlagIsOptional() throws {
        let base = #"{"userId":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","username":"a","email":"a@b","roles":["Client"],"profileType":"Client","hasProfilePicture":false"#
        let old = try APIClient.decoder.decode(Profile.self, from: Data((base + "}").utf8))
        XCTAssertNil(old.isCoachInClientProfile)
        let coach = try APIClient.decoder.decode(Profile.self, from: Data((base + #","isCoachInClientProfile":true}"#).utf8))
        XCTAssertEqual(coach.isCoachInClientProfile, true)
    }
}
