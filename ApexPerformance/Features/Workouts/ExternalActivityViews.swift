//
//  ExternalActivityViews.swift
//  ApexPerformance
//

import SwiftUI

/// A workout from another device in a list: activity icon, the app that
/// recorded it ("Garmin Connect") and duration · distance · kcal · heart rate.
/// Looks apart from the Apex training cards (no picture, outlined icon).
struct ExternalActivityCardView: View {
    let activity: ExternalActivity

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: activity.systemImage)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.apexAccentText)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.apexMainColor.opacity(0.12)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: DateFormatter.dateWithDots.string(from: activity.startedAt))
                        .font(.subheadline.weight(.semibold))
                    Text(verbatim: activity.sourceName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                }

                Text(verbatim: activity.typeName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text(verbatim: activity.summary)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .apexCardBackground()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Small sheet with everything known about an activity. The client can
/// remove their own from Apex (it stays in Apple Health); the coach only reads.
struct ExternalActivityDetailSheet: View {
    let activity: ExternalActivity
    var canDelete = false
    var onDeleted: ((UUID) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var toastManager: ToastManager
    @State private var isDeleting = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        Image(systemName: activity.systemImage)
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(Color.apexAccentText)
                            .frame(width: 56, height: 56)
                            .background(Circle().fill(Color.apexMainColor.opacity(0.12)))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: activity.typeName)
                                .font(.title3.weight(.semibold))
                            Text(verbatim: activity.sourceName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(spacing: 0) {
                        row("date", DateFormatter.dateWithDots.string(from: activity.startedAt))
                        row("external_activity_time",
                            "\(Self.timeFormatter.string(from: activity.startedAt)) – \(Self.timeFormatter.string(from: activity.endedAt))")
                        row("external_activity_duration", ExternalActivity.durationText(activity.durationSeconds))
                        if let distance = activity.distanceText {
                            row("external_activity_distance", distance)
                        }
                        if let energy = activity.activeEnergyKcal {
                            row("external_activity_energy", "\(AppNumber.text(energy)) kcal")
                        }
                        if let average = activity.avgHeartRate {
                            row("external_activity_avg_hr", "\(average) bpm")
                        }
                        if let maximum = activity.maxHeartRate {
                            row("external_activity_max_hr", "\(maximum) bpm")
                        }
                    }
                    .padding(.horizontal, 16)
                    .apexCardBackground()

                    if canDelete {
                        Button(role: .destructive) {
                            Task { await delete() }
                        } label: {
                            if isDeleting {
                                ProgressView()
                            } else {
                                Text("external_activity_remove")
                            }
                        }
                        .buttonStyle(ApexDestructiveButtonStyle())
                        .disabled(isDeleting)

                        Text("external_activity_remove_hint")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .background(Color.apexBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: value)
                    .fontWeight(.semibold)
            }
            .font(.subheadline)
            .padding(.vertical, 12)
            Divider()
        }
    }

    @MainActor
    private func delete() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await ExternalActivity.delete(id: activity.id)
            onDeleted?(activity.id)
            dismiss()
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }
}

/// "Aktivnosti s drugih uređaja ovaj mjesec: 6 · 4 h 20 min".
struct ExternalActivitiesMonthCard: View {
    let activities: [ExternalActivity]

    var body: some View {
        let totals = ExternalActivity.monthTotals(activities)
        HStack(spacing: 14) {
            Image(systemName: "applewatch")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Color.apexAccentText)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text("external_activities_month")
                    .apexSectionTitle()
                Text(verbatim: "\(totals.count) · \(ExternalActivity.durationText(totals.seconds))")
                    .font(.title3.weight(.semibold))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .apexCardBackground()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("external-activities-month")
    }
}

/// "Poveži aktivnosti": asks Apple Health for workouts when it wasn't asked yet.
struct ConnectActivitiesButton: View {
    var onConnected: () -> Void = {}

    @State private var isNeeded = false
    @State private var isConnecting = false

    var body: some View {
        Group {
            if isNeeded {
                VStack(alignment: .leading, spacing: 10) {
                    Text("external_activities_connect_hint")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        Task {
                            isConnecting = true
                            defer { isConnecting = false }
                            try? await AppleHealth.connectWorkouts()
                            isNeeded = await AppleHealth.needsWorkoutsPermission()
                            onConnected()
                        }
                    } label: {
                        if isConnecting {
                            ProgressView()
                        } else {
                            Text("external_activities_connect")
                        }
                    }
                    .buttonStyle(ApexPrimaryButtonStyle(systemImage: "applewatch"))
                    .disabled(isConnecting)
                    .accessibilityIdentifier("connect-activities")
                }
                .padding(16)
                .apexCardBackground()
            }
        }
        .task {
            isNeeded = await AppleHealth.needsWorkoutsPermission()
        }
    }
}

/// A client's activities from other devices, newest first, read-only for
/// the coach (from client details), removable by the client.
struct ExternalActivitiesListView: View {
    var clientId: UUID? = nil
    var clientName = ""
    var canDelete = false

    @EnvironmentObject private var toastManager: ToastManager
    @State private var activities: [ExternalActivity] = []
    @State private var isLoading = false
    @State private var selected: ExternalActivity?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    if !clientName.isEmpty {
                        Text(verbatim: clientName)
                            .apexLabel()
                    }
                    Text("external_activities_title")
                        .apexTitle()
                }

                if !activities.isEmpty {
                    ExternalActivitiesMonthCard(activities: activities)
                }

                if activities.isEmpty, !isLoading {
                    CardView {
                        EmptyStateView(systemImage: "applewatch", message: "external_activities_empty")
                    }
                } else {
                    LazyVStack(spacing: 12) {
                        ShowMoreForEach(items: activities) { activity in
                            Button {
                                selected = activity
                            } label: {
                                ExternalActivityCardView(activity: activity)
                            }
                            .buttonStyle(.apexPlain)
                            .accessibilityIdentifier("external-activity-row")
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color.apexBackground)
        .overlay {
            if isLoading && activities.isEmpty {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await Task { await load() }.value }
        .task { await Task { await load() }.value }
        .sheet(item: $selected) { activity in
            ExternalActivityDetailSheet(activity: activity, canDelete: canDelete) { id in
                activities.removeAll { $0.id == id }
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            activities = try await ExternalActivity.load(clientId: clientId)
        } catch let error where error.isCancellation {
            return
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }
}
