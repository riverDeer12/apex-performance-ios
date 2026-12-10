//
//  DateManager.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 17.01.2026..
//

import Foundation
import SwiftUI

struct DateManager{
    /// A day as the API takes it, e.g. "2026-10-26": the day on the phone's
    /// calendar. Not UTC, where local midnight is still the day before.
    static let apiDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    
}




