//
//  AuthManager.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 16.12.2025..
//

import Foundation

final class AuthManager: ObservableObject {
    
    @Published var isAuthenticated = false
    // Set when the user was logged out because the session expired,
    // so login can tell why.
    @Published var sessionExpired = false
    
    private var sessionExpiredObserver: NSObjectProtocol?
    
    init() {
        // UI tests (App Store screenshots) start logged out,
        // so each test can log in with its own account.
        if ProcessInfo.processInfo.arguments.contains("-uiTestResetLogin") {
            KeychainService.shared.deleteToken()
        }
        validateToken()
        
        sessionExpiredObserver = NotificationCenter.default.addObserver(
            forName: .sessionExpired, object: nil, queue: .main
        ) { [weak self] _ in
            self?.expireSession()
        }
    }
    
    deinit {
        if let sessionExpiredObserver {
            NotificationCenter.default.removeObserver(sessionExpiredObserver)
        }
    }
    
    /// Logs out a user whose session ended (401 or expired token)
    /// and shows login with a message.
    func expireSession() {
        guard isAuthenticated else { return }
        KeychainService.shared.deleteToken()
        sessionExpired = true
        isAuthenticated = false
        HomeWidgetWriter.loggedOut()
    }
    
    /// Checks the token again, e.g. when the app comes back to the foreground.
    func checkSession() {
        guard isAuthenticated else { return }
        if let token = KeychainService.shared.getToken(), JWTDecoder.isTokenValid(token) {
            return
        }
        expireSession()
    }
    
    var token: String? {
        KeychainService.shared.getToken()
    }
    
    var userPermissions: [String] {
        guard let token = KeychainService.shared.getToken() else { return [] }
        return JWTDecoder.getUserPermissions(token: token)
    }
    
    var userRole: String {
        guard let token = KeychainService.shared.getToken() else { return "" }
        return JWTDecoder.getUserRole(token: token)
    }
    
    var userId: UUID? {
        guard let token = KeychainService.shared.getToken() else { return nil }
        return JWTDecoder.getUserId(token: token)
    }
    
    var username: String {
        guard let token = KeychainService.shared.getToken() else { return "" }
        return JWTDecoder.getUsername(token: token)
    }
    
    func validateToken() {
        guard let token = KeychainService.shared.getToken(),
              JWTDecoder.isTokenValid(token) else {
            logout()
            return
        }
        
        isAuthenticated = true
    }
    
    func login(token: String) {
        KeychainService.shared.saveToken(token)
        sessionExpired = false
        isAuthenticated = true
    }
    
    func logout() {
        // Needs the login token, deleted next.
        LiveActivityPushService.unregisterDevice()
        KeychainService.shared.deleteToken()
        isAuthenticated = false
        Task { @MainActor in TrainingLiveActivity.endAll() }
        // The home screen widget asks to log in.
        HomeWidgetWriter.loggedOut()
    }
    
    func hasPermission(permission: String) -> Bool {
        return userPermissions.contains(permission)
    }
    
    func hasRole(role: String) -> Bool{
        return userRole == role;
    }

    /// Approving or rejecting appointments and requests is for staff only; a
    /// client sees their own bookings waiting for the coach, without the buttons.
    static func canApproveAppointments(role: String) -> Bool {
        !role.isEmpty && role != "Client"
    }

    var canApproveAppointments: Bool {
        Self.canApproveAppointments(role: userRole)
    }
    
    func sendLoginRequest(username: String, password: String, profile: String? = nil) async throws -> LoginResponse {
        
        let url = AppEnvironment.apiURL.appendingPathComponent("authentication/login")
                
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            LoginRequest(username: username, password: password, profile: profile)
        )
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard 200..<300 ~= http.statusCode else {
            throw Self.loginError(statusCode: http.statusCode, data: data)
        }
        
        return try JSONDecoder().decode(LoginResponse.self, from: data)
    }

    /// Why login failed, with the API's error code so `mapError` shows its
    /// text: wrong username or password ("1102") or too many attempts
    /// ("1500"). Other answers (e.g. 5xx) stay a network error.
    static func loginError(statusCode: Int, data: Data) -> Error {
        switch statusCode {
        case 400, 401:
            guard let response = try? JSONDecoder().decode(ApiErrorResponse.self, from: data) else {
                return ApiError.server(message: statusCode == 401 ? wrongCredentials : "error_something_went_wrong")
            }
            // An unknown username gets the same answer as a wrong password,
            // so login doesn't tell which usernames exist.
            guard response.errors?.values.contains(where: { $0.contains(userNotFound) }) == true
                    || response.message == userNotFound else {
                return ApiError.validation(response)
            }
            return ApiError.server(message: wrongCredentials)
        case 429:
            // The API's body has the code too, a proxy's may not.
            return ApiError.server(message: tooManyRequests)
        default:
            return URLError(.badServerResponse)
        }
    }

    // The API's error codes, translated in Localizable.
    private static let wrongCredentials = "1102"
    private static let userNotFound = "1202"
    private static let tooManyRequests = "1500"
}
