//
//  AuthManagerTests.swift
//  ApexPerformanceTests
//

import XCTest
@testable import ApexPerformance

final class AuthManagerTests: XCTestCase {

    override func setUp() {
        super.setUp()
        KeychainService.shared.deleteToken()
    }

    override func tearDown() {
        KeychainService.shared.deleteToken()
        super.tearDown()
    }

    private func makeToken(
        name: String = "milan",
        permissions: [String] = ["CanGetAppointments"],
        role: String = "Coach",
        exp: Int = Int(Date().timeIntervalSince1970) + 3600
    ) -> String {
        let header = try! JSONSerialization.data(withJSONObject: ["alg": "HS256", "typ": "JWT"])
        let payload: [String: Any] = [
            "name": name,
            "sub": "1",
            "permissions": permissions,
            "role": role,
            "exp": exp,
            "iat": Int(Date().timeIntervalSince1970),
            "nbf": Int(Date().timeIntervalSince1970)
        ]
        let payloadData = try! JSONSerialization.data(withJSONObject: payload)
        return "\(header.base64EncodedString()).\(payloadData.base64EncodedString()).signature"
    }

    func testInit_withNoStoredToken_isNotAuthenticated() {
        let authManager = AuthManager()
        XCTAssertFalse(authManager.isAuthenticated)
        XCTAssertNil(authManager.token)
    }

    func testInit_withValidStoredToken_isAuthenticated() {
        KeychainService.shared.saveToken(makeToken())

        let authManager = AuthManager()

        XCTAssertTrue(authManager.isAuthenticated)
    }

    func testInit_withExpiredStoredToken_logsOutAndClearsToken() {
        KeychainService.shared.saveToken(makeToken(exp: Int(Date().timeIntervalSince1970) - 3600))

        let authManager = AuthManager()

        XCTAssertFalse(authManager.isAuthenticated)
        XCTAssertNil(authManager.token)
    }

    func testLogin_persistsTokenAndSetsAuthenticated() {
        let authManager = AuthManager()
        let token = makeToken(name: "sarah", role: "Client")

        authManager.login(token: token)

        XCTAssertTrue(authManager.isAuthenticated)
        XCTAssertEqual(authManager.token, token)
        XCTAssertEqual(authManager.username, "sarah")
        XCTAssertEqual(authManager.userRole, "Client")
    }

    func testLogout_clearsTokenAndAuthenticatedState() {
        let authManager = AuthManager()
        authManager.login(token: makeToken())

        authManager.logout()

        XCTAssertFalse(authManager.isAuthenticated)
        XCTAssertNil(authManager.token)
    }

    func testHasPermission_reflectsTokenPermissions() {
        let authManager = AuthManager()
        authManager.login(token: makeToken(permissions: ["CanGetClients", "CanGetWorkouts"]))

        XCTAssertTrue(authManager.hasPermission(permission: "CanGetClients"))
        XCTAssertFalse(authManager.hasPermission(permission: "CanGetAppointmentRequests"))
    }

    func testHasRole_reflectsTokenRole() {
        let authManager = AuthManager()
        authManager.login(token: makeToken(role: "Coach"))

        XCTAssertTrue(authManager.hasRole(role: "Coach"))
        XCTAssertFalse(authManager.hasRole(role: "Client"))
    }

    func testHasPermission_withNoStoredToken_isFalse() {
        let authManager = AuthManager()
        XCTAssertFalse(authManager.hasPermission(permission: "CanGetClients"))
    }

    // MARK: - Failed login

    private func localized(_ key: String) -> String {
        String(localized: String.LocalizationValue(key))
    }

    private func loginMessage(_ statusCode: Int, _ body: String) -> String {
        mapError(AuthManager.loginError(statusCode: statusCode, data: Data(body.utf8)))
    }

    func testWrongPasswordShowsTheApisMessageNotANetworkError() {
        // As the API answers a wrong password (FastEndpoints ThrowError).
        let body = #"{"statusCode":400,"message":"One or more errors occurred!","errors":{"generalErrors":["1102"]}}"#
        XCTAssertEqual(loginMessage(400, body), localized("1102"))
        XCTAssertNotEqual(localized("1102"), "1102", "the code has a translation")
        XCTAssertNotEqual(loginMessage(400, body), localized("error_network"))
    }

    func testUnknownUsernameShowsTheSameMessageAsAWrongPassword() {
        let body = #"{"statusCode":400,"message":"One or more errors occurred!","errors":{"generalErrors":["1202"]}}"#
        XCTAssertEqual(loginMessage(400, body), localized("1102"))
    }

    func testUnauthorizedWithoutABodyIsWrongCredentials() {
        XCTAssertEqual(loginMessage(401, ""), localized("1102"))
    }

    func testTooManyAttemptsSaysToWait() {
        let body = #"{"statusCode":429,"message":"Too many requests.","errors":{"generalErrors":["1500"]}}"#
        XCTAssertEqual(loginMessage(429, body), localized("1500"))
        XCTAssertNotEqual(localized("1500"), "1500", "the code has a translation")
        // A proxy's 429 without the API's body.
        XCTAssertEqual(loginMessage(429, "Too Many Requests"), localized("1500"))
    }

    func testFieldErrorsOfTheLoginFormAreShownWithTheField() {
        let body = #"{"statusCode":400,"message":"One or more errors occurred!","errors":{"password":["1000"]}}"#
        XCTAssertEqual(loginMessage(400, body), "Password: \(localized("1000"))")
    }

    func testServerErrorsStayANetworkError() {
        XCTAssertEqual(loginMessage(500, ""), localized("error_network"))
        XCTAssertEqual(loginMessage(503, "<html>"), localized("error_network"))
    }

    // MARK: - Coach login profile (coach or client)

    func testLoginRequestLeavesOutProfileWhenNotChosen() throws {
        let json = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(LoginRequest(username: "milan", password: "x"))
        ) as? [String: Any]
        XCTAssertNil(json?["profile"])
    }

    func testLoginRequestSendsTheChosenProfile() throws {
        let json = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(LoginRequest(username: "milan", password: "x", profile: "Client"))
        ) as? [String: Any]
        XCTAssertEqual(json?["profile"] as? String, "Client")
    }

    func testCoachChoosesHowToLogIn() throws {
        let body = #"{"token":"t","profile":"Coach","profiles":["Coach","Client"]}"#
        let response = try JSONDecoder().decode(LoginResponse.self, from: Data(body.utf8))
        XCTAssertTrue(response.needsProfileChoice)
        XCTAssertEqual(response.profile, LoginResponse.coachProfile)
    }

    func testClientAndOlderApiLogInWithoutAChoice() throws {
        let client = #"{"token":"t","profile":"Client","profiles":[]}"#
        XCTAssertFalse(try JSONDecoder().decode(LoginResponse.self, from: Data(client.utf8)).needsProfileChoice)
        let older = #"{"token":"t"}"#
        XCTAssertFalse(try JSONDecoder().decode(LoginResponse.self, from: Data(older.utf8)).needsProfileChoice)
    }
}
