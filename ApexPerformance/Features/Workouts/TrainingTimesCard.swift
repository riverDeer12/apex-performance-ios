//
//  TrainingTimesCard.swift
//  ApexPerformance
//

import SwiftUI

/// Start, end and the client's heart rate of a training. Staff mark the
/// start and end; the client's iPhone adds the heart rate from Apple Health.
struct TrainingTimesCard: View {
    @Binding var training: Training
    let isStaff: Bool
    var onChanged: ((Training) -> Void)? = nil

    @EnvironmentObject private var toastManager: ToastManager

    @State private var isSaving = false
    // Start, End or Clear of a training of a session changes every training of the session:
    // asked first, naming the clients (since 23.12.2026). Nil while nothing is asked.
    @State private var pending: PendingTimes?

    struct PendingTimes {
        let startedAt: Date?
        let endedAt: Date?
        // The session's trainings that change, this one first.
        let trainings: [Training]

        var clears: Bool { startedAt == nil }
        // Changed times delete the heart rate, which can't be brought back.
        var losesHeartRate: Bool { clears && trainings.contains { $0.heartRate != nil } }
        var names: String {
            trainings.map { [$0.client.firstName, $0.client.lastName].compactMap { $0 }.joined(separator: " ") }
                .joined(separator: ", ")
        }
    }
    @State private var isReadingHealth = false
    @State private var hasNoMeasurements = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    // Clients see the card once the coach marked the training.
    private var isShown: Bool {
        isStaff || training.startedAt != nil || training.heartRate != nil
    }

    var body: some View {
        if isShown {
            CardView(title: "training_time") {
                VStack(alignment: .leading, spacing: 14) {
                    times
                    if isStaff {
                        staffButtons
                    }
                    heartRate
                }
            }
            .padding(.horizontal, 20)
            .confirmationDialog(pendingTitle, isPresented: isAsking, titleVisibility: .visible, presenting: pending) { asked in
                Button(role: asked.clears ? .destructive : nil) {
                    Task { await save(asked) }
                } label: {
                    Text(asked.clears ? "clear_training_times" : (asked.endedAt != nil ? "end_training" : "start_training"))
                }
                Button("cancel", role: .cancel) {}
            } message: { asked in
                pendingMessage(asked)
            }
        }
    }

    @ViewBuilder
    private var times: some View {
        if let start = training.startedAt {
            HStack(spacing: 0) {
                value("training_started", Self.timeFormatter.string(from: start))
                if let end = training.endedAt {
                    value("training_ended", Self.timeFormatter.string(from: end))
                    let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
                    value("training_duration", String(localized: "duration_minutes \(minutes)"))
                } else {
                    Label("training_in_progress", systemImage: "timer")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity)
                }
            }
        } else if isStaff {
            Text("training_time_hint")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var staffButtons: some View {
        if training.startedAt == nil {
            Button {
                Task { await ask(startedAt: .now, endedAt: nil) }
            } label: {
                Text("start_training")
            }
            .buttonStyle(ApexPrimaryButtonStyle(systemImage: "play.fill"))
            .disabled(isSaving)
        } else if training.endedAt == nil {
            Button {
                Task { await ask(startedAt: training.startedAt, endedAt: .now) }
            } label: {
                Text("end_training")
            }
            .buttonStyle(ApexPrimaryButtonStyle(systemImage: "stop.fill"))
            .disabled(isSaving)
        }
        if training.startedAt != nil {
            Button(role: .destructive) {
                Task { await ask(startedAt: nil, endedAt: nil) }
            } label: {
                Text("clear_training_times")
                    .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.apexPlain)
            .foregroundStyle(.red)
            .disabled(isSaving)
        }
    }

    @ViewBuilder
    private var heartRate: some View {
        if let heartRate = training.heartRate {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Label("heart_rate", systemImage: "heart.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.red)
                    // Where the client's phone read it.
                    if let source = heartRate.sourceName {
                        Text(verbatim: "· \(source)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 0) {
                    value("heart_rate_min", "\(heartRate.min)", unit: "bpm")
                    value("heart_rate_average", "\(heartRate.average)", unit: "bpm")
                    value("heart_rate_max", "\(heartRate.max)", unit: "bpm")
                }
            }
        } else if training.endedAt != nil {
            if isStaff {
                Text("heart_rate_from_client_hint")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if AppleHealth.isAvailable {
                VStack(alignment: .leading, spacing: 8) {
                    if hasNoMeasurements {
                        Text("no_heart_rate_measurements")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    Button {
                        Task { await readHealth() }
                    } label: {
                        if isReadingHealth {
                            ProgressView()
                        } else {
                            Text("read_heart_rate_apple_health")
                        }
                    }
                    .buttonStyle(ApexPrimaryButtonStyle(systemImage: "heart.fill"))
                    .disabled(isReadingHealth)
                    Text("apple_health_hint")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func value(_ title: LocalizedStringKey, _ text: String, unit: LocalizedStringKey? = nil) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: text)
                    .font(.title3.weight(.semibold))
                if let unit {
                    Text(unit)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Actions

    @MainActor
    private var isAsking: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }

    private var pendingTitle: Text {
        guard let pending else { return Text(verbatim: "") }
        if pending.clears { return Text("clear_times_question") }
        return pending.endedAt != nil ? Text("end_session_question") : Text("start_session_question")
    }

    private func pendingMessage(_ asked: PendingTimes) -> Text {
        let now = Self.timeFormatter.string(from: .now)
        let names = asked.names
        let text: Text
        if asked.clears {
            text = Text("clear_times_info \(names)")
        } else if asked.endedAt != nil {
            text = Text("end_session_info \(now) \(names)")
        } else {
            text = Text("session_start_info \(now) \(names)")
        }
        return asked.losesHeartRate ? text + Text(verbatim: "\n\n") + Text("clear_times_heart_rate") : text
    }

    /// Start and End of a training on its own happen at once (with Undo); of a session, and
    /// Clear always, they are asked first with every client named.
    @MainActor
    private func ask(startedAt: Date?, endedAt: Date?) async {
        var others: [Training] = []
        if training.sessionId != nil, let session = try? await Training.loadSession(of: training.id) {
            others = session.filter { $0.id != training.id }
        }
        let asked = PendingTimes(startedAt: startedAt, endedAt: endedAt, trainings: [training] + others)
        if others.isEmpty && !asked.clears {
            await save(asked)
        } else {
            pending = asked
        }
    }

    /// Saves the times of every training of the change; Start and End can be undone for a few
    /// seconds (Clear can't: the heart rate is gone).
    @MainActor
    private func save(_ asked: PendingTimes) async {
        let previous = asked.trainings
        isSaving = true
        defer { isSaving = false }

        do {
            training = try await training.settingTimes(startedAt: asked.startedAt, endedAt: asked.endedAt)
            onChanged?(training)
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
            return
        }
        await saveSessionTimes(asked)
        guard !asked.clears else { return }
        toastManager.show(asked.endedAt != nil ? "training_ended_toast" : "training_started_toast", type: .info,
                          duration: 6, action: ToastAction(label: "undo") {
            Task { await undo(previous) }
        })
    }

    /// Puts back the times the trainings had; an End also made them completed, which goes back too.
    @MainActor
    private func undo(_ previous: [Training]) async {
        isSaving = true
        defer { isSaving = false }
        var failed = false
        for before in previous {
            do {
                // The session's other trainings don't move the coach's one Live Activity.
                var undone = try await before.settingTimes(startedAt: before.startedAt, endedAt: before.endedAt,
                                                           updatesActivity: before.id == training.id)
                if !before.isCompleted && undone.isCompleted {
                    undone = try await undone.settingCompletion(false)
                }
                if before.id == training.id { training = undone }
                onChanged?(undone)
            } catch {
                failed = true
            }
        }
        if failed {
            toastManager.show("session_times_not_saved", type: .error)
        }
    }

    /// The other trainings of its session (clients training at the same
    /// time) share the time: they get the same start and end.
    @MainActor
    private func saveSessionTimes(_ asked: PendingTimes) async {
        // A running session keeps the one Live Activity of the coach's iPhone;
        // ended or cleared ones end theirs.
        let isRunning = asked.startedAt != nil && asked.endedAt == nil
        var failed = false
        for other in asked.trainings where other.id != training.id {
            do {
                let updated = try await other.settingTimes(startedAt: asked.startedAt, endedAt: asked.endedAt,
                                                           updatesActivity: !isRunning)
                onChanged?(updated)
            } catch {
                failed = true
            }
        }
        if failed {
            toastManager.show("session_times_not_saved", type: .error)
        }
    }

    @MainActor
    private func readHealth() async {
        isReadingHealth = true
        defer { isReadingHealth = false }

        do {
            try await AppleHealth.connect()
            if let heartRate = try await AppleHealth.send(for: training) {
                training.heartRate = heartRate
                hasNoMeasurements = false
                onChanged?(training)
            } else {
                hasNoMeasurements = true
            }
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }
}

extension Training {
    private struct TimesRequest: Encodable {
        let startedAt: String?
        let endedAt: String?
        // This iPhone shows the training's Live Activity itself: the backend
        // starts it by push only on the other devices.
        let deviceToken: String?
        // Only if the training still runs with this start (the end reminder's
        // button tapped after it was ended or restarted elsewhere).
        var onlyIfRunning: Bool? = nil
    }

    private struct TimesResponse: Decodable {
        let startedAt: Date?
        let endedAt: Date?
        let heartRate: Training.HeartRate?
        // Ending a training also completes it.
        let isCompleted: Bool
        let completedAt: Date?
    }

    /// Marks when the training started and ended (PUT trainings/{id}/times,
    /// staff only); the Live Activity follows.
    /// `updatesActivity` false: another training of its session has the
    /// activity (one for the session on the coach's iPhone).
    @MainActor
    func settingTimes(startedAt: Date?, endedAt: Date?, updatesActivity: Bool = true) async throws -> Training {
        let response = try await Self.putTimes(id: id, startedAt: startedAt, endedAt: endedAt)
        var updated = self
        updated.startedAt = response.startedAt
        updated.endedAt = response.endedAt
        updated.heartRate = response.heartRate
        updated.isCompleted = response.isCompleted
        updated.completedAt = response.completedAt
        if updatesActivity {
            TrainingLiveActivity.update(for: updated)
        }
        return updated
    }

    /// Ends the training from the button of its Live Activity, and the other
    /// trainings of its session (clients training at the same time).
    @MainActor
    static func endFromLiveActivity(id: UUID, startedAt: Date) async throws {
        let endedAt = Date.now
        let response = try await putTimes(id: id, startedAt: startedAt, endedAt: endedAt)
        TrainingLiveActivity.ended(id, startedAt: response.startedAt ?? startedAt, endedAt: response.endedAt ?? endedAt)
        await endSiblings(of: [id], startedAt: startedAt, endedAt: endedAt)
    }

    /// Ends the training from "End training" of the reminder that it still
    /// runs an hour after its start, only if it still runs with that start.
    /// The reminder of a session names all its trainings (`otherIds`); those
    /// of the session started on this iPhone are ended too.
    @MainActor
    static func endFromReminder(id: UUID, startedAt: Date, otherIds: [UUID] = []) async throws {
        let endedAt = Date.now
        let response = try await putTimes(id: id, startedAt: startedAt, endedAt: endedAt, onlyIfRunning: true)
        // Ended here or elsewhere: its activity on this iPhone ends.
        if let ended = response.endedAt {
            TrainingLiveActivity.ended(id, startedAt: response.startedAt ?? startedAt, endedAt: ended)
        }
        await endSiblings(of: [id] + otherIds, startedAt: startedAt, endedAt: endedAt)
    }

    /// The other trainings of the session end at the same time, only those
    /// still running with the shared start. One that fails stays running
    /// and is ended from its own screen.
    @MainActor
    private static func endSiblings(of ids: [UUID], startedAt: Date, endedAt: Date) async {
        // Started on this iPhone (kept on it) or elsewhere (the API knows the session).
        var fromAPI: [UUID] = []
        if let first = ids.first, let session = try? await loadSession(of: first) {
            fromAPI = session.filter { $0.endedAt == nil && $0.startedAt != nil }.map(\.id)
        }
        var others: [UUID] = []
        for id in ids + ids.flatMap({ TrainingSessionRegistry.siblings(of: $0) }) + fromAPI where !others.contains(id) {
            others.append(id)
        }
        others.removeAll { $0 == ids.first }
        for other in others {
            do {
                let response = try await putTimes(id: other, startedAt: startedAt, endedAt: endedAt, onlyIfRunning: true)
                if let ended = response.endedAt {
                    TrainingLiveActivity.ended(other, startedAt: response.startedAt ?? startedAt, endedAt: ended)
                }
            } catch {
                #if DEBUG
                print("Training \(other) of the session not ended: \(error)")
                #endif
            }
        }
    }

    /// Undo of an end from the reminder or the Live Activity: running again from their start and
    /// not completed. One that fails stays ended.
    @MainActor
    static func undoEnd(ids: [UUID], startedAt: Date) async {
        struct CompletionRequest: Encodable { let isCompleted: Bool }
        struct CompletionResponse: Decodable { let isCompleted: Bool }
        for id in ids {
            do {
                // The API starts its Live Activities again by push.
                _ = try await putTimes(id: id, startedAt: startedAt, endedAt: nil)
                let url = AppEnvironment.apiURL.appendingPathComponent("trainings/\(id.uuidString)/completion")
                let _: CompletionResponse = try await APIClient.shared.request(
                    url, method: .put, body: JSONEncoder().encode(CompletionRequest(isCompleted: false)))
            } catch {
                #if DEBUG
                print("End of training \(id) not undone: \(error)")
                #endif
            }
        }
    }

    @MainActor
    private static func putTimes(id: UUID, startedAt: Date?, endedAt: Date?,
                                 onlyIfRunning: Bool = false) async throws -> TimesResponse {
        let formatter = ISO8601DateFormatter()
        let request = TimesRequest(startedAt: startedAt.map(formatter.string(from:)),
                                   endedAt: endedAt.map(formatter.string(from:)),
                                   deviceToken: PushTokenService.registeredToken,
                                   onlyIfRunning: onlyIfRunning ? true : nil)
        let url = AppEnvironment.apiURL.appendingPathComponent("trainings/\(id.uuidString)/times")
        return try await APIClient.shared.request(url, method: .put, body: JSONEncoder().encode(request))
    }

    /// Icon of the status in lists: planned, in progress or completed.
    var statusIcon: String {
        isCompleted ? "checkmark.circle" : (isInProgress ? "timer" : "calendar")
    }

    /// "Planiran", "U tijeku" or "Odrađen": the status in words, next to its icon and colour.
    var statusText: String {
        isCompleted ? String(localized: "completed") : (isInProgress ? String(localized: "in_progress") : String(localized: "planned"))
    }

    var statusTint: Color {
        isCompleted ? .green : (isInProgress ? Color.apexMainColor : .orange)
    }
}
