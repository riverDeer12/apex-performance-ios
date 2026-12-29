//
//  LocalizationTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

/// The app's texts (Localizable.xcstrings, compiled into the app per
/// language): every Croatian text is translated to English, Italian and
/// German, and the translations keep the placeholders the code fills.
final class LocalizationTests: XCTestCase {

    private let languages = ["hr", "en", "it", "de"]

    /// Compiled texts of one language: plain ones and plurals.
    private func table(_ language: String) throws -> [String: Any] {
        let bundle = Bundle(for: AuthManager.self)
        let folder = try XCTUnwrap(bundle.path(forResource: language, ofType: "lproj"), "\(language).lproj is missing")
        var table: [String: Any] = [:]
        for file in ["Localizable.strings", "Localizable.stringsdict"] {
            let path = (folder as NSString).appendingPathComponent(file)
            if let texts = NSDictionary(contentsOfFile: path) as? [String: Any] {
                table.merge(texts) { current, _ in current }
            }
        }
        return table
    }

    private func placeholders(_ text: String) -> Int {
        let regex = try? NSRegularExpression(pattern: #"%(\d+\$)?(lld|ld|d|@|f)"#)
        return regex?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0
    }

    func testEveryAppLanguageHasItsTexts() throws {
        for language in AppLanguage.allCases where language != .system {
            XCTAssertTrue(languages.contains(language.rawValue), language.rawValue)
            XCTAssertGreaterThan(try table(language.rawValue).count, 500, language.rawValue)
        }
    }

    func testEveryCroatianTextIsTranslated() throws {
        let croatian = try table("hr")
        // Keys that are only punctuation or placeholders need no translation.
        let keys = croatian.keys.filter { $0.rangeOfCharacter(from: .letters) != nil }
        for language in languages.dropFirst() {
            let translated = try table(language)
            let missing = keys.filter { translated[$0] == nil }.sorted()
            XCTAssertTrue(missing.isEmpty, "\(language) is missing: \(missing.prefix(20))")
        }
    }

    func testTranslationsKeepThePlaceholders() throws {
        let croatian = try table("hr")
        for language in languages.dropFirst() {
            let translated = try table(language)
            for (key, value) in croatian {
                guard let text = value as? String, let other = translated[key] as? String else { continue }
                XCTAssertEqual(placeholders(other), placeholders(text), "\(language): \(key)")
            }
        }
    }

    func testAPIErrorCodesAndNotificationTextsExist() throws {
        let croatian = try table("hr")
        // Codes the API answers with (ErrorCodes) and texts the app sets in code.
        for key in ["1000", "1001", "1306", "session_expired", "error_no_internet", "error_timed_out", "error_network",
                    "error_unexpected_response", "error_something_went_wrong", "end_training",
                    "widget_log_in", "widget_no_appointment", "widget_no_more_appointments_today"] {
            XCTAssertNotNil(croatian[key], key)
        }
    }
}
