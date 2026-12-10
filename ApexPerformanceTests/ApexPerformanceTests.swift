//
//  ApexPerformanceTests.swift
//  ApexPerformanceTests
//
//  Created by Milan Trbojevic on 15.12.2025..
//

import XCTest
@testable import ApexPerformance

@MainActor
final class NotificationRouterTests: XCTestCase {

    func testPackageReminderOpensThePackage() {
        let router = NotificationRouter.shared
        router.pendingTab = nil

        router.handle(notificationType: "package_reminder")

        XCTAssertEqual(router.pendingTab, .package)
        router.pendingTab = nil
    }
}
