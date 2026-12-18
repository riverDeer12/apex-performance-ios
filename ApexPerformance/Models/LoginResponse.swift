//
//  LoginResponse.swift
//  ApexPerformance
//
//

import Foundation

struct LoginResponse: Decodable {
    let token: String
    /// The profile this login uses ("Coach" or "Client").
    var profile: String? = nil
    /// The profiles the user can log in with; a coach has "Coach" and "Client".
    var profiles: [String]? = nil

    static let coachProfile = "Coach"
    static let clientProfile = "Client"

    /// A coach chooses whether to log in as a coach or as a client
    /// (their own trainings), as on the web.
    var needsProfileChoice: Bool {
        (profiles ?? []).count > 1
    }
}

