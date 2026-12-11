//
//  ApiClient.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 16.12.2025..
//

import Foundation

@MainActor
final class APIClient {
    
    static let shared = APIClient()
    private init() {}
    
    private var token: String? {
        KeychainService.shared.getToken()
    }
    
    // Shared with the chat hub, which decodes the same JSON.
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        
        // Handles: 2025-12-18T10:00:00+01:00 and also with milliseconds
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)
            
            // try with fractional seconds
            if let date = iso.date(from: str) { return date }
            
            // fallback: no fractional seconds
            let iso2 = ISO8601DateFormatter()
            iso2.formatOptions = [.withInternetDateTime]
            if let date = iso2.date(from: str) { return date }
            
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date: \(str)"
            )
        }
        
        return decoder
    }()
    
    /// Body of a POST that sends no data, e.g. approving an appointment. Actions that change
    /// data never go by GET; an empty JSON body also gives the request a Content-Length,
    /// which the server (IIS) requires on a POST.
    static let emptyBody = Data("{}".utf8)

    func request<T: Decodable>(
        _ url: URL,
        method: HTTPMethod = .get,
        body: Data? = nil,
        headers: [String: String] = [:]
    ) async throws -> T {
        
        let data = try await requestData(url, method: method, body: body, headers: headers)

        do {
            let decoded = try Self.decoder.decode(T.self, from: data)
            #if DEBUG
            print("✅ Successfully decoded response")
            #endif
            return decoded
        } catch {
            #if DEBUG
            print("❌ Decoding error: \(error)")
            #endif
            throw error
        }
    }

    // Raw response body, for endpoints that return files
    // or no content (e.g. 204 on delete).
    @discardableResult
    func requestData(
        _ url: URL,
        method: HTTPMethod = .get,
        body: Data? = nil,
        headers: [String: String] = [:]
    ) async throws -> Data {
        
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        
        // Default headers
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        // Bearer token
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        
        // Custom headers (optional)
        headers.forEach {
            request.setValue($0.value, forHTTPHeaderField: $0.key)
        }
        
        #if DEBUG
        print("🌐 API Request Debug")
        print("URL: \(url.absoluteString)")
        print("Method: \(method.rawValue)")
        #endif

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            #if DEBUG
            print("❌ Bad server response")
            #endif
            throw URLError(.badServerResponse)
        }

        #if DEBUG
        print("📥 Response Status: \(http.statusCode)")
        #endif

        if http.statusCode == 401 {
            #if DEBUG
            print("❌ Unauthorized (401)")
            #endif
            // The session expired or the token is no longer valid,
            // AuthManager logs the user out and login is shown.
            if token != nil {
                NotificationCenter.default.post(name: .sessionExpired, object: nil)
            }
            throw AuthError.unauthorized
        }

        guard 200..<300 ~= http.statusCode else {
            #if DEBUG
            print("❌ Error status code: \(http.statusCode)")
            #endif
            if let apiError = try? JSONDecoder().decode(ApiErrorResponse.self, from: data) {
                #if DEBUG
                print("❌ API Error: \(apiError)")
                #endif
                throw ApiError.validation(apiError)
            } else {
                #if DEBUG
                print("❌ Unknown server error - couldn't parse error response")
                #endif
                throw ApiError.server(message: "error_something_went_wrong")
            }
        }

        return data
    }
}


enum AuthError: Error {
    case unauthorized
}

extension Notification.Name {
    /// Posted when the API answers 401 to a logged in request.
    static let sessionExpired = Notification.Name("sessionExpired")
}

enum HTTPMethod: String {
    case get     = "GET"
    case post    = "POST"
    case put     = "PUT"
    case patch   = "PATCH"
    case delete  = "DELETE"
}
