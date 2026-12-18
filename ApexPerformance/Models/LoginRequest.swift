//
//  LoginRequest.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 16.12.2025..
//

import Foundation

struct LoginRequest: Encodable {
    let username: String
    let password: String
    /// A coach can log in as a client ("Client") to see their own trainings.
    /// Left out (nil) logs in with the user's usual profile.
    var profile: String? = nil
}
