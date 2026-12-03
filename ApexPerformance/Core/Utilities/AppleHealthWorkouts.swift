//
//  AppleHealthWorkouts.swift
//  ApexPerformance
//

import Foundation
import HealthKit

/// Workouts other apps write into Apple Health (Garmin Connect, Apple Watch,
/// Strava, Polar...): read on the client's iPhone and sent to the server, so
/// the client and their coach see them next to the Apex trainings. Only new
/// ones since the last sync are sent (anchored query), from the last 30 days.
extension AppleHealth {
    private static let workoutsConnectedKey = "appleHealthWorkoutsConnected"
    private static let workoutsAnchorKey = "appleHealthWorkoutsAnchor"
    private static let workoutsBatch = 100

    private static let distanceTypes: [HKQuantityType] = [
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
        HKQuantityType(.distanceSwimming), HKQuantityType(.distanceDownhillSnowSports),
        HKQuantityType(.distanceWheelchair)
    ]

    /// Workouts with their distance, energy and heart rate.
    static var workoutReadTypes: Set<HKObjectType> {
        Set([HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
            + distanceTypes)
    }

    /// The client allowed reading workouts once (iOS doesn't tell whether reading was allowed).
    static var isWorkoutsConnected: Bool {
        UserDefaults.standard.bool(forKey: workoutsConnectedKey)
    }

    static func connectWorkouts() async throws {
        try await store.requestAuthorization(toShare: [], read: workoutReadTypes)
        UserDefaults.standard.set(true, forKey: workoutsConnectedKey)
    }

    /// Asked together with heart rate or the daily overview.
    static func markWorkoutsConnected() {
        UserDefaults.standard.set(true, forKey: workoutsConnectedKey)
    }

    /// Whether the "connect activities" button is needed: never asked for workouts.
    static func needsWorkoutsPermission() async -> Bool {
        guard isAvailable else { return false }
        guard isWorkoutsConnected else { return true }
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: workoutReadTypes)
        return status == .shouldRequest
    }

    @MainActor private static var isSyncingWorkouts = false

    /// Sends the client's workouts that are new since the last sync. Workouts
    /// Apex itself wrote and the ones covering more than half of an Apex
    /// training (the training recorded on the watch) are left out. The trainings
    /// are loaded only when there is something to send and none were given.
    @MainActor
    static func syncWorkouts(trainings: [Training]? = nil) async {
        guard isAvailable, isWorkoutsConnected, !isSyncingWorkouts,
              let token = KeychainService.shared.getToken(),
              JWTDecoder.getUserRole(token: token) == "Client",
              let userId = JWTDecoder.getUserId(token: token) else { return }
        isSyncingWorkouts = true
        defer { isSyncingWorkouts = false }

        // Per user: another client logging in on this iPhone starts from the beginning.
        let anchorKey = "\(workoutsAnchorKey).\(userId.uuidString)"
        let since = Calendar.current.date(byAdding: .day, value: -syncedDays, to: .now) ?? .now
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil))],
            anchor: loadAnchor(anchorKey)
        )
        guard let result = try? await descriptor.result(for: store) else { return }

        let ownBundle = Bundle.main.bundleIdentifier
        let workouts = result.addedSamples.filter { $0.sourceRevision.source.bundleIdentifier != ownBundle }

        if !workouts.isEmpty {
            var known = trainings
            if known == nil {
                known = try? await Training.loadStartedOrCompleted()
            }
            let windows = (known ?? []).compactMap { training -> (Date, Date)? in
                guard let start = training.startedAt, let end = training.endedAt else { return nil }
                return (start, end)
            }
            var items: [SaveExternalActivitiesRequest.Item] = []
            for workout in workouts where !windows.contains(where: {
                ExternalActivity.overlapsTraining(start: workout.startDate, end: workout.endDate,
                                                  trainingStart: $0.0, trainingEnd: $0.1)
            }) {
                items.append(await item(for: workout))
            }

            var start = 0
            while start < items.count {
                let chunk = Array(items[start..<min(start + workoutsBatch, items.count)])
                let url = AppEnvironment.apiURL.appendingPathComponent("external-activities")
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                do {
                    let _: SaveExternalActivitiesResponse = try await APIClient.shared.request(
                        url, method: .put, body: encoder.encode(SaveExternalActivitiesRequest(activities: chunk))
                    )
                } catch {
                    // The anchor stays: everything is read and sent again next time (saved by its id).
                    return
                }
                start += workoutsBatch
            }
        }

        saveAnchor(result.newAnchor, key: anchorKey)
    }

    private static func item(for workout: HKWorkout) async -> SaveExternalActivitiesRequest.Item {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heartStatistics = workout.statistics(for: HKQuantityType(.heartRate))
        var average = heartStatistics?.averageQuantity()?.doubleValue(for: bpm)
        var maximum = heartStatistics?.maximumQuantity()?.doubleValue(for: bpm)
        // Apps like Garmin Connect write heart rate samples apart from the workout.
        if average == nil, let measured = try? await heartRate(from: workout.startDate, to: workout.endDate) {
            average = Double(measured.average)
            maximum = Double(measured.max)
        }

        let distance = distanceTypes.lazy
            .compactMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }
            .first { $0 > 0 }
        let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?.doubleValue(for: .kilocalorie())

        return SaveExternalActivitiesRequest.Item(
            source: Training.HeartRate.appleHealth,
            sourceApp: workout.sourceRevision.source.name,
            externalId: workout.uuid.uuidString,
            activityType: activityType(workout.workoutActivityType).rawValue,
            startedAt: workout.startDate,
            endedAt: workout.endDate,
            durationSeconds: Int(workout.duration.rounded()),
            distanceMeters: distance,
            activeEnergyKcal: energy.flatMap { $0 > 0 ? $0 : nil },
            avgHeartRate: average.map { Int($0.rounded()) },
            maxHeartRate: maximum.map { Int($0.rounded()) }
        )
    }

    static func activityType(_ type: HKWorkoutActivityType) -> ExternalActivityType {
        switch type {
        case .running: .running
        case .walking: .walking
        case .hiking: .hiking
        case .cycling, .handCycling: .cycling
        case .swimming, .waterFitness, .swimBikeRun: .swimming
        case .rowing, .paddleSports: .rowing
        case .elliptical: .elliptical
        case .stairClimbing, .stairs, .stepTraining: .stairClimbing
        case .traditionalStrengthTraining: .strength
        case .functionalStrengthTraining, .crossTraining, .coreTraining, .mixedCardio: .functional
        case .highIntensityIntervalTraining, .jumpRope: .hiit
        case .yoga, .taiChi: .yoga
        case .pilates, .barre: .pilates
        case .flexibility, .mindAndBody, .cooldown, .preparationAndRecovery: .mobility
        case .cardioDance, .socialDance: .dance
        case .boxing, .kickboxing, .martialArts, .wrestling: .martialArts
        case .tennis, .badminton, .squash, .tableTennis, .racquetball, .pickleball: .racket
        case .soccer, .basketball, .volleyball, .handball, .americanFootball, .rugby, .hockey,
             .baseball, .softball, .cricket, .australianFootball, .lacrosse: .teamSport
        case .downhillSkiing, .crossCountrySkiing, .snowboarding, .skatingSports, .snowSports: .winterSport
        default: .other
        }
    }

    private static func loadAnchor(_ key: String) -> HKQueryAnchor? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    private static func saveAnchor(_ anchor: HKQueryAnchor, key: String) {
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
