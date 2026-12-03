//
//  ExternalActivity.swift
//  ApexPerformance
//

import Foundation

/// A workout the client did outside Apex (Garmin Connect, Apple Watch,
/// Strava, Polar...), read from Apple Health on the client's iPhone (or from
/// Health Connect on Android) and kept on the server, so the client and their
/// coach see it next to the Apex trainings.
struct ExternalActivity: Codable, Identifiable, Hashable {
    let id: UUID
    let clientId: UUID
    // "apple_health" or "health_connect".
    let source: String
    // App that wrote it, e.g. "Garmin Connect".
    let sourceApp: String?
    let externalId: String
    // running, cycling, walking, swimming, strength, hiit, yoga... or other.
    let activityType: String
    let startedAt: Date
    let endedAt: Date
    let durationSeconds: Int
    let distanceMeters: Double?
    let activeEnergyKcal: Double?
    let avgHeartRate: Int?
    let maxHeartRate: Int?

    /// The app that recorded it, or where the phone read it.
    var sourceName: String {
        if let sourceApp, !sourceApp.isEmpty { return sourceApp }
        return source == Training.HeartRate.healthConnect
            ? "Health Connect"
            : String(localized: "heart_rate_source_apple_health")
    }

    var typeName: String {
        ExternalActivityType(rawValue: activityType)?.name ?? String(localized: "external_type_other")
    }

    var systemImage: String {
        (ExternalActivityType(rawValue: activityType) ?? .other).systemImage
    }

    /// "1 h 05 min · 8,2 km · 512 kcal · ♥ 142", what is known.
    var summary: String {
        [
            Self.durationText(durationSeconds),
            distanceText,
            activeEnergyKcal.map { "\(Int($0.rounded()).formatted()) kcal" },
            avgHeartRate.map { "♥ \($0)" }
        ]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }

    var distanceText: String? {
        guard let distanceMeters, distanceMeters >= 1 else { return nil }
        return SetPace.distance(Int(distanceMeters.rounded()))
    }

    /// "45 min", "1 h 05 min".
    static func durationText(_ seconds: Int) -> String {
        let minutes = max(0, (seconds + 30) / 60)
        let hours = minutes / 60
        return hours > 0
            ? String(format: "%d h %02d min", hours, minutes % 60)
            : "\(minutes) min"
    }

    // MARK: - Server

    /// The client's own activities (clientId nil) or a client's, for their coach.
    @MainActor
    static func load(clientId: UUID? = nil, from: Date? = nil) async throws -> [ExternalActivity] {
        var components = URLComponents(url: AppEnvironment.apiURL.appendingPathComponent("external-activities"),
                                       resolvingAgainstBaseURL: false)
        var items: [URLQueryItem] = []
        if let clientId { items.append(URLQueryItem(name: "clientId", value: clientId.uuidString)) }
        if let from { items.append(URLQueryItem(name: "from", value: ISO8601DateFormatter().string(from: from))) }
        components?.queryItems = items.isEmpty ? nil : items
        guard let url = components?.url else { return [] }
        return try await APIClient.shared.request(url)
    }

    /// Removes the client's own activity from Apex; it stays in Apple Health.
    @MainActor
    static func delete(id: UUID) async throws {
        let url = AppEnvironment.apiURL.appendingPathComponent("external-activities/\(id.uuidString)")
        try await APIClient.shared.requestData(url, method: .delete)
    }

    // MARK: - Rules

    /// A workout that covers more than half of an Apex training's marked time
    /// is that training itself (the watch recorded it), not another activity.
    static func overlapsTraining(start: Date, end: Date, trainingStart: Date, trainingEnd: Date) -> Bool {
        let shorter = min(end.timeIntervalSince(start), trainingEnd.timeIntervalSince(trainingStart))
        guard shorter > 0 else { return false }
        let overlap = min(end, trainingEnd).timeIntervalSince(max(start, trainingStart))
        return overlap > shorter / 2
    }

    /// Activities in the month of the date: count and total time.
    static func monthTotals(_ activities: [ExternalActivity], in date: Date = .now,
                            calendar: Calendar = .current) -> (count: Int, seconds: Int) {
        let month = activities.filter { calendar.isDate($0.startedAt, equalTo: date, toGranularity: .month) }
        return (month.count, month.reduce(0) { $0 + $1.durationSeconds })
    }
}

/// What the phone sends: PUT external-activities with { activities: [...] }.
struct SaveExternalActivitiesRequest: Encodable {
    struct Item: Encodable, Equatable {
        let source: String
        let sourceApp: String?
        let externalId: String
        let activityType: String
        let startedAt: Date
        let endedAt: Date
        let durationSeconds: Int
        let distanceMeters: Double?
        let activeEnergyKcal: Double?
        let avgHeartRate: Int?
        let maxHeartRate: Int?
    }

    let activities: [Item]
}

struct SaveExternalActivitiesResponse: Decodable {
    let created: Int
    let updated: Int
}

/// Kinds the server knows; HKWorkoutActivityType and Health Connect exercise
/// types are mapped to these.
enum ExternalActivityType: String, CaseIterable {
    case running, walking, hiking, cycling, swimming, rowing, elliptical
    case stairClimbing = "stair_climbing"
    case strength, functional, hiit, yoga, pilates, mobility, dance
    case martialArts = "martial_arts"
    case racket
    case teamSport = "team_sport"
    case winterSport = "winter_sport"
    case other

    var name: String {
        switch self {
        case .running: String(localized: "external_type_running")
        case .walking: String(localized: "external_type_walking")
        case .hiking: String(localized: "external_type_hiking")
        case .cycling: String(localized: "external_type_cycling")
        case .swimming: String(localized: "external_type_swimming")
        case .rowing: String(localized: "external_type_rowing")
        case .elliptical: String(localized: "external_type_elliptical")
        case .stairClimbing: String(localized: "external_type_stair_climbing")
        case .strength: String(localized: "external_type_strength")
        case .functional: String(localized: "external_type_functional")
        case .hiit: String(localized: "external_type_hiit")
        case .yoga: String(localized: "external_type_yoga")
        case .pilates: String(localized: "external_type_pilates")
        case .mobility: String(localized: "external_type_mobility")
        case .dance: String(localized: "external_type_dance")
        case .martialArts: String(localized: "external_type_martial_arts")
        case .racket: String(localized: "external_type_racket")
        case .teamSport: String(localized: "external_type_team_sport")
        case .winterSport: String(localized: "external_type_winter_sport")
        case .other: String(localized: "external_type_other")
        }
    }

    var systemImage: String {
        switch self {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .rowing: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .stairClimbing: "figure.stair.stepper"
        case .strength: "figure.strengthtraining.traditional"
        case .functional: "figure.strengthtraining.functional"
        case .hiit: "figure.highintensity.intervaltraining"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .mobility: "figure.flexibility"
        case .dance: "figure.dance"
        case .martialArts: "figure.boxing"
        case .racket: "figure.tennis"
        case .teamSport: "figure.soccer"
        case .winterSport: "figure.skiing.downhill"
        case .other: "figure.mixed.cardio"
        }
    }
}
