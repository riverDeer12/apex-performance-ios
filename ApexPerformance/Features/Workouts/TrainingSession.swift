//
//  TrainingSession.swift
//  ApexPerformance
//

import Foundation

/// Trainings of clients who train at the same time with the coach
/// ("Separate trainings, one time"): every client has their own training
/// (name, exercises, sets, notes), all of them share one time. Each training
/// is saved as a normal training of its client, so history, progress,
/// records and packages work as before. The state of the session form
/// (TrainingSessionFormView) without SwiftUI, so it is unit tested.
struct TrainingSession {

    /// One client of the session and what their training form reports.
    struct Participant: Identifiable, Equatable {
        // The form's own id, not the client's.
        let id: UUID
        let clientId: UUID
        let firstName: String
        let lastName: String
        var pictureUrl: String? = nil

        var trainingName = ""
        // Sets with something entered (reps, weight, time or distance).
        var enteredSets = 0
        var lastSet: SetActivity? = nil
        var hasChanges = false
        // Name written and every exercise complete: the session can be saved.
        var isValid = false
        // Not planned and not completed: started with the session's time.
        var startsOnSave = true
        // Marked as completed: saved as a completed training (the save review says so).
        var completesOnSave = false
        // The training already exists on the server (autosaved or saved).
        var saved: Training? = nil
        // Kept on the device to be saved when the connection is back.
        var isQueued = false
        // The form's key in the save queue.
        var queueKey: UUID? = nil
        // The saved training being edited (a session opened to edit).
        var existing: Training? = nil
        // Exercises with a workout picked, in the training's order.
        var exercises: [SessionExercise] = []
        // What keeps the training from being saved, nil when it can be.
        var problem: TrainingProblem? = nil

        init(id: UUID = UUID(), clientId: UUID, firstName: String?, lastName: String?, pictureUrl: String? = nil) {
            self.id = id
            self.clientId = clientId
            self.firstName = firstName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.lastName = lastName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.pictureUrl = pictureUrl
        }

        var fullName: String {
            [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
        }

        // "Ana"; the last name when there is no first name.
        var shortName: String {
            firstName.isEmpty ? fullName : firstName
        }

        /// Saved or kept on the device: closing the form loses nothing of it.
        var isPersisted: Bool {
            saved != nil || isQueued || existing != nil
        }

        /// The training on the server: edited, autosaved or saved.
        var serverTraining: Training? {
            saved ?? existing
        }
    }

    /// The set entered last in a training, for the line about the other client:
    /// "Marko: last set 2 min ago (Squat 3/4)".
    struct SetActivity: Equatable {
        let at: Date
        let exerciseName: String
        // Sets of the exercise with something entered, and all its sets.
        let enteredSets: Int
        let setCount: Int

        // "Squat 3/4", "3/4" without the exercise's name.
        var summary: String {
            let count = "\(enteredSets)/\(setCount)"
            return exerciseName.isEmpty ? count : "\(exerciseName) \(count)"
        }
    }

    /// An exercise of a client's training as it is in the form, so it can be
    /// copied into the other clients' trainings.
    struct SessionExercise: Equatable {
        struct ExerciseSet: Equatable {
            var reps = ""
            var weight = ""
            var isDropSet = false
            var durationSeconds: Int? = nil
            var distance = ""
        }

        let workoutId: UUID
        var isSupersetWithPrevious = false
        var paceType: String? = nil
        var sets: [ExerciseSet] = []
    }

    /// Exercises copied into a client's training; the id tells one copy from the next.
    struct ExerciseCopy: Equatable {
        let id = UUID()
        // The client they were entered for first: "Copied from Ana".
        let fromName: String
        let exercises: [SessionExercise]
        // The others' training name, for a training without one yet.
        var trainingName: String? = nil
    }

    /// Why a client's training can't be saved yet, told when Save is tapped.
    enum TrainingProblem: Equatable {
        case missingName
        // An exercise without a workout picked.
        case exerciseNotPicked
        // A value out of its limits (reps, weight, distance, note, sets).
        case invalidValues
    }

    enum SaveOutcome: Equatable {
        case saved
        // No connection: saved later from the queue.
        case queued
        case failed(message: String)
    }

    /// What one Save of all trainings ended with, once every form answered.
    enum SaveAllResult: Equatable {
        // Every training is saved or kept on the device.
        case saved(anyQueued: Bool)
        // These trainings were not saved (in the session's order); the others were.
        case failed([UUID])
    }

    /// Sent as the session id to take a training out of its session.
    static let noSession = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Whether to open a saved training's edit as a session: only staff, and
    /// only when the API returned more than the training itself.
    static func opensAsSession(_ trainings: [Training], isStaff: Bool) -> Bool {
        isStaff && trainings.count > 1
    }

    /// Worth asking the API for the training's session: it has a session id, or
    /// it was started (older sessions are grouped by their start).
    static func mayHaveSession(_ training: Training) -> Bool {
        training.sessionId != nil || training.startedAt != nil
    }

    private(set) var participants: [Participant]
    private(set) var activeId: UUID
    // The shared start: when the first training's name was written.
    private(set) var startedAt: Date?
    // Forms still saving during a Save of all trainings, and their answers.
    private(set) var pendingSaves: Set<UUID> = []
    private(set) var outcomes: [UUID: SaveOutcome] = [:]
    // The client each workout was entered for first (workout id → form id).
    private var exerciseOwners: [UUID: UUID] = [:]
    // Workouts already copied into a client's training, not copied again
    // (also when the coach removed them there).
    private var copied: [UUID: Set<UUID>] = [:]

    init(first: Participant, startedAt: Date? = nil) {
        participants = [first]
        activeId = first.id
        self.startedAt = startedAt
    }

    /// A saved session opened to edit, with the given client's training shown.
    init?(editing participants: [Participant], selected: UUID?, startedAt: Date?) {
        guard let first = participants.first else { return nil }
        self.participants = participants
        activeId = participants.first { $0.id == selected }?.id ?? first.id
        self.startedAt = startedAt
    }

    var active: Participant {
        participants.first { $0.id == activeId } ?? participants[0]
    }

    /// More than one client: the form shows the shared time and the switcher.
    var isShared: Bool {
        participants.count > 1
    }

    var isSaving: Bool {
        !pendingSaves.isEmpty
    }

    func contains(clientId: UUID) -> Bool {
        participants.contains { $0.clientId == clientId }
    }

    func participant(_ id: UUID) -> Participant? {
        participants.first { $0.id == id }
    }

    // MARK: - Clients

    /// Adds a client's training and shows it; false when the client is in already.
    @discardableResult
    mutating func add(_ participant: Participant) -> Bool {
        guard !contains(clientId: participant.clientId), !isSaving else { return false }
        participants.append(participant)
        activeId = participant.id
        return true
    }

    /// Only with another client left, and not while saving.
    func canRemove(_ id: UUID) -> Bool {
        isShared && !isSaving && participant(id) != nil
    }

    /// Asked first when something of the training would be lost.
    func needsConfirmationToRemove(_ id: UUID) -> Bool {
        guard let participant = participant(id) else { return false }
        return participant.enteredSets > 0 || participant.isPersisted
    }

    /// Removes a client's training; the one next to it is shown if it was.
    @discardableResult
    mutating func remove(_ id: UUID) -> Participant? {
        guard canRemove(id), let index = participants.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = participants.remove(at: index)
        outcomes[id] = nil
        copied[id] = nil
        if activeId == id {
            activeId = participants[min(index, participants.count - 1)].id
        }
        return removed
    }

    mutating func select(_ id: UUID) {
        guard participant(id) != nil else { return }
        activeId = id
    }

    mutating func update(_ id: UUID, _ change: (inout Participant) -> Void) {
        guard let index = participants.firstIndex(where: { $0.id == id }) else { return }
        change(&participants[index])
    }

    // MARK: - Copying exercises

    /// A client's form told its exercises: the workouts new in the session
    /// are remembered as entered for this client.
    mutating func noteExercises(_ exercises: [SessionExercise], of id: UUID) {
        guard participant(id) != nil else { return }
        update(id) { $0.exercises = exercises }
        for exercise in exercises {
            if let owner = exerciseOwners[exercise.workoutId], participant(owner) != nil { continue }
            exerciseOwners[exercise.workoutId] = id
        }
    }

    /// Clients training together mostly do the same exercises: the exercises
    /// entered for the other clients that this client's new training doesn't
    /// have yet, each from the client it was entered for first, with its sets
    /// (the coach changes the reps or weights that differ). Each workout is
    /// copied once, so one the coach removed doesn't come back. A saved
    /// training opened to edit gets nothing. A training without a name gets
    /// the others' name too. Nil when there is nothing to copy.
    mutating func takeExercisesToCopy(into id: UUID) -> ExerciseCopy? {
        guard isShared, !isSaving, let target = participant(id), target.existing == nil else { return nil }
        var done = copied[id, default: []]
        var have = Swift.Set(target.exercises.map(\.workoutId))
        done.formUnion(have)
        var result: [SessionExercise] = []
        var sources: [Participant] = []
        // The last workout of the training as it will be, for supersets.
        var lastWorkout = target.exercises.last?.workoutId

        for source in participants where source.id != id {
            for (index, exercise) in source.exercises.enumerated() {
                let workoutId = exercise.workoutId
                guard !done.contains(workoutId), !have.contains(workoutId),
                      owner(of: workoutId)?.id == source.id else { continue }
                var copy = exercise
                // Still in a superset only when it follows the same exercise here too.
                let previous = index > 0 ? source.exercises[index - 1].workoutId : nil
                copy.isSupersetWithPrevious = exercise.isSupersetWithPrevious && previous != nil && previous == lastWorkout
                result.append(copy)
                have.insert(workoutId)
                done.insert(workoutId)
                lastWorkout = workoutId
                if !sources.contains(where: { $0.id == source.id }) { sources.append(source) }
            }
        }
        copied[id] = done

        // Trainings done together are usually called the same.
        var trainingName: String?
        if target.trainingName.isEmpty {
            let named = (sources + participants.filter { $0.id != id }).first { !$0.trainingName.isEmpty }
            trainingName = named?.trainingName
        }
        guard !result.isEmpty || trainingName != nil else { return nil }
        return ExerciseCopy(fromName: sources.map(\.shortName).joined(separator: ", "), exercises: result,
                            trainingName: trainingName)
    }

    /// The client the workout was entered for first, or the first one who has it.
    private func owner(of workoutId: UUID) -> Participant? {
        if let id = exerciseOwners[workoutId], let owner = participant(id),
           owner.exercises.contains(where: { $0.workoutId == workoutId }) {
            return owner
        }
        return participants.first { $0.exercises.contains { $0.workoutId == workoutId } }
    }

    // MARK: - Shared time

    /// The first name written starts the time of all trainings; later ones
    /// (and clients added later) keep it. True when it started now.
    @discardableResult
    mutating func start(at date: Date) -> Bool {
        guard startedAt == nil else { return false }
        startedAt = date
        return true
    }

    // MARK: - Texts

    /// Segment of the switcher: "Ana · Upper body", "Ana" before the name is written.
    func segmentLabel(_ participant: Participant) -> String {
        let name = participant.trainingName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? participant.shortName : "\(participant.shortName) · \(name)"
    }

    /// "Ana · Marko" in the header.
    var headerNames: String {
        participants.map(\.shortName).joined(separator: " · ")
    }

    /// Clients on the coach's Live Activity: the full name of one, "Ana, Marko" of more.
    var activityClientNames: String {
        isShared ? participants.map(\.shortName).joined(separator: ", ") : participants[0].fullName
    }

    /// The training the Live Activity is linked to: the first client's.
    var leader: Participant {
        participants[0]
    }

    /// Clients other than the shown one, for the lines under its exercises.
    var others: [Participant] {
        participants.filter { $0.id != activeId }
    }

    var canSave: Bool {
        !isSaving && participants.allSatisfy(\.isValid)
    }

    /// The first training that can't be saved yet, the shown one first, and why:
    /// Save shows it and tells what is missing.
    var firstIncomplete: (participant: Participant, problem: TrainingProblem)? {
        let ordered = [active] + others
        guard let participant = ordered.first(where: { !$0.isValid }) else { return nil }
        return (participant, participant.problem ?? .missingName)
    }

    var hasChanges: Bool {
        participants.contains(where: \.hasChanges)
    }

    var isPersisted: Bool {
        participants.contains(where: \.isPersisted)
    }

    // MARK: - Save all

    /// Every training is saved (again), also those saved by an earlier try,
    /// so changes made after it aren't lost. Returns the forms that save now.
    mutating func beginSaveAll() -> [UUID] {
        guard canSave else { return [] }
        outcomes = [:]
        pendingSaves = Set(participants.map(\.id))
        return participants.map(\.id)
    }

    /// A form's answer; the result once every form answered, nil before.
    mutating func record(_ outcome: SaveOutcome, for id: UUID) -> SaveAllResult? {
        guard pendingSaves.remove(id) != nil else { return nil }
        outcomes[id] = outcome
        guard pendingSaves.isEmpty else { return nil }

        let failed = participants.map(\.id).filter {
            if case .failed = outcomes[$0] { return true }
            return false
        }
        if !failed.isEmpty {
            return .failed(failed)
        }
        return .saved(anyQueued: outcomes.values.contains(.queued))
    }

    /// The server's message of a training that was not saved.
    func failureMessage(_ id: UUID) -> String? {
        if case .failed(let message) = outcomes[id] { return message }
        return nil
    }
}

/// Trainings started together in a session, so ending one from the Live
/// Activity or the reminder ends all of them. Kept on the device for a day.
enum TrainingSessionRegistry {
    private static let storageKey = "trainingSessions"
    private static let keptFor: TimeInterval = 24 * 60 * 60

    private struct Group: Codable {
        var trainingIds: [UUID]
        var updatedAt: Date
    }

    /// A training of the session was created (and started).
    static func add(_ trainingId: UUID, toSession sessionKey: UUID, defaults: UserDefaults = .standard,
                    now: Date = .now) {
        var groups = read(defaults).filter { now.timeIntervalSince($0.value.updatedAt) < keptFor }
        var group = groups[sessionKey.uuidString] ?? Group(trainingIds: [], updatedAt: now)
        if !group.trainingIds.contains(trainingId) {
            group.trainingIds.append(trainingId)
        }
        group.updatedAt = now
        groups[sessionKey.uuidString] = group
        write(groups, defaults)
    }

    /// The other trainings of the session the training belongs to (none for a training on its own).
    static func siblings(of trainingId: UUID, defaults: UserDefaults = .standard) -> [UUID] {
        guard let group = read(defaults).values.first(where: { $0.trainingIds.contains(trainingId) }) else {
            return []
        }
        return group.trainingIds.filter { $0 != trainingId }
    }

    private static func read(_ defaults: UserDefaults) -> [String: Group] {
        guard let data = defaults.data(forKey: storageKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Group].self, from: data)) ?? [:]
    }

    private static func write(_ groups: [String: Group], _ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(groups), forKey: storageKey)
    }
}
