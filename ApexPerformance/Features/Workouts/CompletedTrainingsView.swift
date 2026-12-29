//
//  CompletedTrainingsView.swift
//  ApexPerformance
//

import SwiftUI

/// Client's tab with the trainings their coach marked as completed.
struct CompletedTrainingsView: View {

    @State private var trainings: [Training] = []
    // Used for the exercise pictures.
    @State private var workouts: [UUID: Workout] = [:]
    @State private var searchText = ""
    @State private var isLoading = false
    // Training a tapped push opens.
    @State private var openedTraining: Training?
    @State private var showsOpenedTraining = false
    // Workouts from other devices (Garmin Connect, Apple Watch...) via Apple Health.
    @State private var activities: [ExternalActivity] = []
    @State private var filter: TrainingsFilter = .all
    @State private var selectedActivity: ExternalActivity?
    // A coach in their own client profile: sees their planned trainings too, the calendar and the import.
    @State private var isCoachInClientProfile = false
    @State private var selectedDay = TrainingCalendar.calendar.startOfDay(for: .now)
    @State private var showsImport = false

    enum TrainingsFilter: Hashable {
        case calendar, all, apex, other
    }

    /// A training or an activity from another device, mixed by date in "All".
    enum Entry: Identifiable {
        case training(Training)
        case activity(ExternalActivity)

        var id: String {
            switch self {
            case .training(let training): "training-\(training.id)"
            case .activity(let activity): "activity-\(activity.id)"
            }
        }

        var date: Date {
            switch self {
            case .training(let training): training.date
            case .activity(let activity): activity.startedAt
            }
        }
    }

    @EnvironmentObject private var toastManager: ToastManager
    @ObservedObject private var notificationRouter = NotificationRouter.shared

    private var filteredTrainings: [Training] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return trainings }
        return trainings.filter { training in
            training.name.localizedStandardContains(query)
                || training.exercises.contains { $0.workoutName.allValues.contains { $0.localizedStandardContains(query) } }
        }
    }

    /// The filter is there on an iPhone (Apple Health) or once there are activities.
    private var showsFilter: Bool {
        isCoachInClientProfile || AppleHealth.isAvailable || !activities.isEmpty
    }

    private var filteredActivities: [ExternalActivity] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return activities }
        return activities.filter {
            $0.typeName.localizedStandardContains(query) || $0.sourceName.localizedStandardContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ApexScreenHeader(title: "my_trainings")
                        .padding(.horizontal, 20)
                        .padding(.top, 8)

                    searchField
                        .padding(.horizontal, 20)

                    if showsFilter {
                        Picker(selection: $filter) {
                            if isCoachInClientProfile {
                                Text("trainings_filter_calendar").tag(TrainingsFilter.calendar)
                            }
                            Text("trainings_filter_all").tag(TrainingsFilter.all)
                            Text(verbatim: "Apex").tag(TrainingsFilter.apex)
                            Text("trainings_filter_other").tag(TrainingsFilter.other)
                        } label: {
                            Text("trainings_filter")
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 20)
                        .accessibilityIdentifier("trainings-filter")
                    }

                    switch filter {
                    case .calendar:
                        importButton
                            .padding(.horizontal, 20)
                        TrainingsMonthCalendar(trainings: filteredTrainings, activities: filteredActivities,
                                               selectedDay: $selectedDay)
                            .padding(.horizontal, 12)
                        dayEntries
                    case .all:
                        if filteredTrainings.isEmpty, filteredActivities.isEmpty, !isLoading {
                            emptyTrainings
                        } else {
                            trainingsSection(title: "trainings_in_progress", trainings: inProgressTrainings)
                            trainingsSection(title: "planned_trainings", trainings: plannedTrainings)
                            entriesSection(title: "completed_trainings", entries: completedEntries)
                        }
                    case .apex:
                        if filteredTrainings.isEmpty, !isLoading {
                            emptyTrainings
                        } else {
                            // Planned trainings are for the coach (shown only to a coach in their
                            // own client profile); started ones are in progress.
                            trainingsSection(title: "trainings_in_progress", trainings: inProgressTrainings)
                            trainingsSection(title: "planned_trainings", trainings: plannedTrainings)
                            trainingsSection(title: "completed_trainings", trainings: completedTrainings)
                        }
                    case .other:
                        ConnectActivitiesButton { Task { await load() } }
                            .padding(.horizontal, 20)
                        if filteredActivities.isEmpty, !isLoading {
                            CardView {
                                EmptyStateView(systemImage: searchText.isEmpty ? "applewatch" : "magnifyingglass",
                                               message: searchText.isEmpty ? "external_activities_empty" : "no_trainings_found")
                            }
                            .padding(.horizontal, 20)
                        } else {
                            if searchText.isEmpty {
                                ExternalActivitiesMonthCard(activities: activities)
                                    .padding(.horizontal, 20)
                            }
                            entriesSection(title: "external_activities_title",
                                           entries: filteredActivities.map(Entry.activity))
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color.apexBackground)
            .overlay {
                if isLoading && trainings.isEmpty {
                    ProgressView()
                }
            }
            .refreshable {
                await Task { await load() }.value
            }
            // Fresh data every time the screen is shown, not only after pulling
            // to refresh. Own task, so leaving the screen doesn't cancel it.
            .task {
                await Task { await load() }.value
                await openPendingTraining()
            }
            .onChange(of: notificationRouter.pendingTrainingId) {
                Task { await openPendingTraining() }
            }
            .sheet(isPresented: $showsImport) {
                TrainingImportSheet {
                    Task { await load() }
                }
            }
            .sheet(item: $selectedActivity) { activity in
                ExternalActivityDetailSheet(activity: activity, canDelete: true) { id in
                    activities.removeAll { $0.id == id }
                }
            }
            .navigationDestination(isPresented: $showsOpenedTraining) {
                if let openedTraining {
                    TrainingDetailView(training: openedTraining, heroImageURL: imageURL(for: openedTraining),
                                       history: trainings)
                        .topBarActions()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .topBarActions(isTabRoot: true)
        }
    }

    /// Opens the training of a tapped push. Clients only see trainings
    /// their coach marked as completed, a planned one shows a message.
    @MainActor
    private func openPendingTraining() async {
        guard let id = notificationRouter.pendingTrainingId else { return }
        notificationRouter.pendingTrainingId = nil

        if !trainings.contains(where: { $0.id == id }) {
            await load()
        }
        if let training = trainings.first(where: { $0.id == id }) {
            openedTraining = training
            showsOpenedTraining = true
        } else {
            toastManager.show("training_not_completed_yet", type: .info)
        }
    }

    private var completedTrainings: [Training] {
        filteredTrainings.filter(\.isCompleted)
    }

    private var inProgressTrainings: [Training] {
        filteredTrainings.filter(\.isInProgress)
    }

    /// Only a coach in their own client profile gets planned trainings from the API.
    private var plannedTrainings: [Training] {
        filteredTrainings.filter { !$0.isCompleted && !$0.isInProgress }.sorted { $0.date < $1.date }
    }

    private var importButton: some View {
        Button {
            showsImport = true
        } label: {
            Text("training_import_title")
        }
        .buttonStyle(ApexPrimaryButtonStyle(systemImage: "square.and.arrow.down"))
        .accessibilityIdentifier("training-import-open")
    }

    /// The trainings and activities of the day chosen in the calendar.
    @ViewBuilder
    private var dayEntries: some View {
        let calendar = TrainingCalendar.calendar
        let entries = (filteredTrainings.map(Entry.training) + filteredActivities.map(Entry.activity))
            .filter { calendar.isDate($0.date, inSameDayAs: selectedDay) }
            .sorted { $0.date < $1.date }
        if entries.isEmpty {
            CardView {
                EmptyStateView(systemImage: "calendar", message: "calendar_day_empty")
            }
            .padding(.horizontal, 20)
        } else {
            entriesSection(title: LocalizedStringKey(DateFormatter.dateWithDots.string(from: selectedDay)),
                           entries: entries)
        }
    }

    private var emptyTrainings: some View {
        CardView {
            EmptyStateView(systemImage: searchText.isEmpty ? "dumbbell" : "magnifyingglass",
                           message: searchText.isEmpty ? "no_client_trainings" : "no_trainings_found")
        }
        .padding(.horizontal, 20)
    }

    /// Completed trainings and activities from other devices, newest first.
    private var completedEntries: [Entry] {
        (completedTrainings.map(Entry.training) + filteredActivities.map(Entry.activity))
            .sorted { $0.date > $1.date }
    }

    @ViewBuilder
    private func entriesSection(title: LocalizedStringKey, entries: [Entry]) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .apexLabel()

                LazyVStack(spacing: 12) {
                    ShowMoreForEach(items: entries) { entry in
                        switch entry {
                        case .training(let training):
                            NavigationLink {
                                TrainingDetailView(training: training, heroImageURL: imageURL(for: training),
                                                   history: trainings)
                                    .topBarActions()
                            } label: {
                                TrainingCardView(training: training, imageURL: imageURL(for: training))
                            }
                            .buttonStyle(.apexPlain)
                            .accessibilityIdentifier("training-row")
                        case .activity(let activity):
                            Button {
                                selectedActivity = activity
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
        }
    }

    @ViewBuilder
    private func trainingsSection(title: LocalizedStringKey, trainings: [Training]) -> some View {
        if !trainings.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .apexLabel()

                LazyVStack(spacing: 12) {
                    ShowMoreForEach(items: trainings) { training in
                        NavigationLink {
                            TrainingDetailView(training: training, heroImageURL: imageURL(for: training),
                                               history: trainings)
                                .topBarActions()
                        } label: {
                            TrainingCardView(training: training, imageURL: imageURL(for: training))
                        }
                        .buttonStyle(.apexPlain)
                        .accessibilityIdentifier("training-row")
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("search_trainings", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(Text("clear"))
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .apexCardBackground(cornerRadius: 10)
    }

    /// Picture of the training's first exercise, when the workout has one.
    private func imageURL(for training: Training) -> URL? {
        training.exercises
            .sorted { $0.order < $1.order }
            .lazy
            .compactMap { self.workouts[$0.workoutId]?.thumbnailUrl }
            .compactMap { URL(string: $0) }
            .first
    }

    @MainActor
    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            // A coach in their own client profile also gets their planned trainings and the calendar.
            let profileURL = AppEnvironment.apiURL.appendingPathComponent("profile")
            if let profile: Profile = try? await APIClient.shared.request(profileURL) {
                let wasCoach = isCoachInClientProfile
                isCoachInClientProfile = profile.isCoachInClientProfile ?? false
                if isCoachInClientProfile, !wasCoach { filter = .calendar }
            }
            trainings = isCoachInClientProfile
                ? try await Training.loadAll()
                : try await Training.loadStartedOrCompleted()
            // Heart rate of trainings the coach marked, once the client connected Apple Health.
            trainings = await AppleHealth.sendMissing(in: trainings)
            // New workouts from other apps, then the client's activities with them.
            await AppleHealth.syncWorkouts(trainings: trainings)
            if let loaded = try? await ExternalActivity.load() {
                activities = loaded
            }
        } catch let error where error.isCancellation {
            return
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }

        // Only pictures, the list works without them.
        if workouts.isEmpty {
            let url = AppEnvironment.apiURL.appendingPathComponent("workouts")
            if let loaded: [Workout] = try? await APIClient.shared.request(url) {
                workouts = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
        }
    }
}

/// Training card with a picture, date and its exercises.
struct TrainingCardView: View {
    let training: Training
    var imageURL: URL? = nil

    private var exerciseNames: [String] {
        training.exercises
            .sorted { $0.order < $1.order }
            .map(\.workoutName.localized)
    }

    var body: some View {
        HStack(spacing: 14) {
            ApexPictureBackground(imageURL: imageURL)
                .frame(width: 96, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(verbatim: DateFormatter.dateWithDots.string(from: training.date))
                        .font(.subheadline.weight(.semibold))

                    if !training.isCompleted {
                        let tint: Color = training.isInProgress ? Color.apexMainColor : .orange
                        Text(training.isInProgress ? "in_progress" : "planned")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(tint.opacity(0.15)))
                    }
                }

                Text(verbatim: training.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(exerciseNames.prefix(3).enumerated()), id: \.offset) { _, name in
                        Text(verbatim: name)
                            .lineLimit(1)
                    }
                    if exerciseNames.count > 3 {
                        Text(verbatim: "+\(exerciseNames.count - 3)")
                    }
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)

                Spacer(minLength: 0)

                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.apexAccent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .apexCardBackground()
        .contentShape(Rectangle())
    }
}

/// Rows of trainings that open their details, used on the client's
/// tab and on client details for coaches.
struct TrainingRowsView: View {
    let trainings: [Training]
    // Set for staff: trainings can then be edited, marked as completed
    // or deleted. Long press a row for the quick actions.
    var onSaved: ((Training) -> Void)? = nil
    var onDeleted: ((UUID) -> Void)? = nil

    @EnvironmentObject private var toastManager: ToastManager
    @State private var trainingToDelete: Training?
    // Staff: a training of a session (clients training at the same time) opens the session.
    @State private var sessionTraining: Training?

    var body: some View {
        VStack(spacing: 0) {
            ShowMoreForEach(items: trainings) { training in
                Group {
                    if onSaved != nil && training.sessionId != nil {
                        Button {
                            sessionTraining = training
                        } label: {
                            rowLabel(training)
                        }
                    } else {
                        NavigationLink {
                            TrainingDetailView(training: training, history: trainings, onSaved: onSaved, onDeleted: onDeleted)
                                .topBarActions()
                        } label: {
                            rowLabel(training)
                        }
                    }
                }
                .buttonStyle(.apexPlain)
                .contextMenu {
                    if onSaved != nil {
                        Button {
                            Task { await toggleCompletion(training) }
                        } label: {
                            completionLabel(isCompleted: training.isCompleted)
                        }

                        Button(role: .destructive) {
                            trainingToDelete = training
                        } label: {
                            Label("delete_training", systemImage: "trash")
                        }
                    }
                }

                if training.id != trainings.last?.id {
                    Divider().padding(.leading, 52)
                }
            }
        }
        .sheet(item: $sessionTraining) { training in
            TrainingEditView(training: training, history: trainings, onSaved: onSaved)
        }
        .confirmationDialog(
            "delete_training_question",
            isPresented: Binding(
                get: { trainingToDelete != nil },
                set: { if !$0 { trainingToDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: trainingToDelete
        ) { training in
            Button("delete", role: .destructive) {
                Task { await delete(training) }
            }
            Button("cancel", role: .cancel) {}
        }
    }

    private func rowLabel(_ training: Training) -> some View {
        SettingsRowView(
            icon: training.statusIcon,
            iconTint: training.statusTint,
            title: Text(verbatim: training.name),
            subtitle: Text(verbatim: "\(training.statusText) · \(DateFormatter.dateWithDots.string(from: training.date)) · ")
                + Text("exercises_count \(training.exercises.count)"),
            showChevron: true,
            badge: onSaved != nil && training.savedByStaff ? "saved_by_staff" : nil
        )
    }

    @MainActor
    private func toggleCompletion(_ training: Training) async {
        do {
            let updated = try await training.settingCompletion(!training.isCompleted)
            onSaved?(updated)
            toastManager.show(
                updated.isCompleted ? "training_marked_completed" : "training_marked_planned",
                type: .success
            )
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }

    @MainActor
    private func delete(_ training: Training) async {
        do {
            let creditReturned = try await Training.delete(id: training.id)
            onDeleted?(training.id)
            toastManager.show(creditReturned ? "training_deleted_credit_returned" : "training_deleted_successfully",
                              type: .success)
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }
}

/// "Mark as completed" or "Mark as planned", depending on the current state.
@ViewBuilder
func completionLabel(isCompleted: Bool) -> some View {
    if isCompleted {
        Label("mark_as_planned", systemImage: "arrow.uturn.backward.circle")
    } else {
        Label("mark_as_completed", systemImage: "checkmark.circle")
    }
}

/// Exercises and sets of one training. Staff can edit it.
struct TrainingDetailView: View {
    @State private var training: Training
    private let heroImageURL: URL?
    // Client's trainings, for the "last time" sets while editing.
    private let history: [Training]
    private let onSaved: ((Training) -> Void)?
    private let onDeleted: ((UUID) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var toastManager: ToastManager
    @EnvironmentObject private var authManager: AuthManager

    @State private var showEditSheet = false
    @State private var showCopySheet = false
    @State private var showDeleteDialog = false
    @State private var isUpdating = false
    // "Save as template" asks for the template's name.
    @State private var showSaveAsTemplate = false
    @State private var templateName = ""
    // New records shown to the client once, the first time the training is opened.
    @State private var celebratedRecords: [TrainingRecords.NewRecord] = []

    // Sets heavier than any earlier set of their exercise.
    private var newRecords: [TrainingRecords.NewRecord] {
        TrainingRecords.newRecords(in: training, history: history)
    }

    /// Who created, started, ended and completed the training; staff are warned when it wasn't saved by a coach.
    @ViewBuilder
    private var signatureLines: some View {
        if let signature = training.signature {
            let steps: [(String, Training.SignaturePerson?)] = [
                (String(localized: "signature_created"), signature.createdBy),
                (String(localized: "signature_started"), signature.startedBy),
                (String(localized: "signature_ended"), signature.endedBy),
                (String(localized: "signature_completed"), signature.completedBy)
            ]
            let text = steps.compactMap { label, person in person.map { "\(label): \($0.label)" } }.joined(separator: " · ")
            if !text.isEmpty {
                Text(verbatim: text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !authManager.hasRole(role: "Client") && training.savedByStaff {
                Label("saved_by_staff_hint", systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
        }
    }

    init(training: Training, heroImageURL: URL? = nil, history: [Training] = [],
         onSaved: ((Training) -> Void)? = nil, onDeleted: ((UUID) -> Void)? = nil) {
        _training = State(initialValue: training)
        self.heroImageURL = heroImageURL
        self.history = history
        self.onSaved = onSaved
        self.onDeleted = onDeleted
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ApexPictureBackground(imageURL: heroImageURL)
                    .frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: DateFormatter.dateWithDots.string(from: training.date))
                        .font(.subheadline.weight(.semibold))
                    Text(verbatim: training.name)
                        .apexTitle()
                    if let completedAt = training.completedAt {
                        Label {
                            Text("completed_at \(DateFormatter.dateAndTimeWithDots.string(from: completedAt))")
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        .font(.subheadline)
                        .foregroundStyle(.green)
                    } else if training.isInProgress {
                        Label("in_progress", systemImage: "timer")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.apexMainColor)
                    } else {
                        Label("planned", systemImage: "calendar")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                    signatureLines
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)

                if !celebratedRecords.isEmpty {
                    NewRecordBanner(records: celebratedRecords)
                        .padding(.horizontal, 20)
                        .transition(.scale.combined(with: .opacity))
                }

                // Start and end marked by the coach, heart rate from the client's phone (Apple Health or Health Connect).
                TrainingTimesCard(training: $training, isStaff: !authManager.hasRole(role: "Client")) { changed in
                    onSaved?(changed)
                }

                if training.exercises.isEmpty {
                    CardView {
                        Text("no_exercises")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 20)
                }

                TrainingExerciseCards(exercises: training.exercises,
                                      recordSetIds: Set(newRecords.map(\.setId)))

                if let note = training.note, !note.isEmpty {
                    CardView(title: "notes") {
                        ExpandableText(text: note, font: .body)
                    }
                    .padding(.horizontal, 20)
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color.apexBackground)
        .navigationTitle(Text(verbatim: training.name))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // The client's celebration, once per training.
            guard authManager.hasRole(role: "Client"), celebratedRecords.isEmpty else { return }
            let records = newRecords
            guard !records.isEmpty, TrainingRecords.shouldCelebrate(training.id) else { return }
            TrainingRecords.markCelebrated(training.id)
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
                celebratedRecords = records
            }
        }
        .toolbar {
            if onSaved != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showEditSheet = true
                        } label: {
                            Label("edit_training", systemImage: "pencil")
                        }
                        .accessibilityIdentifier("edit-training")

                        Button {
                            Task { await toggleCompletion() }
                        } label: {
                            completionLabel(isCompleted: training.isCompleted)
                        }

                        Button {
                            showCopySheet = true
                        } label: {
                            Label("copy_training", systemImage: "doc.on.doc")
                        }

                        Button {
                            templateName = training.name
                            showSaveAsTemplate = true
                        } label: {
                            Label("save_as_template", systemImage: "bookmark")
                        }

                        if onDeleted != nil {
                            Button(role: .destructive) {
                                showDeleteDialog = true
                            } label: {
                                Label("delete_training", systemImage: "trash")
                            }
                        }
                    } label: {
                        if isUpdating {
                            ProgressView()
                        } else {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(Color.apexMainColor)
                        }
                    }
                    .disabled(isUpdating)
                    .accessibilityLabel(Text("training_actions"))
                    .accessibilityIdentifier("training-actions")
                }
            }
        }
        .alert("save_as_template", isPresented: $showSaveAsTemplate) {
            TextField("name", text: $templateName)
            Button("save") {
                Task { await saveAsTemplate() }
            }
            .disabled(templateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("cancel", role: .cancel) {}
        } message: {
            Text("save_as_template_hint")
        }
        .confirmationDialog("delete_training_question", isPresented: $showDeleteDialog, titleVisibility: .visible) {
            Button("delete", role: .destructive) {
                Task { await delete() }
            }
            Button("cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showEditSheet) {
            // A training of a session opens the session with all its trainings.
            TrainingEditView(training: training, history: history) { saved in
                if saved.id == training.id {
                    training = saved
                }
                onSaved?(saved)
            }
        }
        .sheet(isPresented: $showCopySheet) {
            // The copy is a new training, so it is only added to the list.
            TrainingSessionFormView(copying: training, history: history) { saved in
                onSaved?(saved)
            }
        }
    }

    @MainActor
    private func toggleCompletion() async {
        isUpdating = true
        defer { isUpdating = false }

        do {
            let updated = try await training.settingCompletion(!training.isCompleted)
            training = updated
            onSaved?(updated)
            toastManager.show(
                updated.isCompleted ? "training_marked_completed" : "training_marked_planned",
                type: .success
            )
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }

    @MainActor
    private func saveAsTemplate() async {
        isUpdating = true
        defer { isUpdating = false }

        let name = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await TrainingTemplate.save(SaveTrainingTemplateRequest(name: name, training: training))
            toastManager.show("template_created", type: .success)
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }

    @MainActor
    private func delete() async {
        isUpdating = true
        defer { isUpdating = false }

        do {
            let creditReturned = try await Training.delete(id: training.id)
            onDeleted?(training.id)
            toastManager.show(creditReturned ? "training_deleted_credit_returned" : "training_deleted_successfully",
                              type: .success)
            dismiss()
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }
}

/// Cards of a training's or template's exercises with their sets,
/// numbered "1.", "2a", "2b"... like the web.
struct TrainingExerciseCards: View {
    let exercises: [Training.Exercise]
    // Sets that are new records, marked with a trophy.
    var recordSetIds: Set<UUID> = []

    var body: some View {
        let sorted = exercises.sorted { $0.order < $1.order }
        let labels = SupersetLabels.labels(linked: sorted.map(\.isSupersetWithPrevious))
        ForEach(Array(sorted.enumerated()), id: \.element.id) { index, exercise in
            let isInSuperset = exercise.isSupersetWithPrevious
                || (index + 1 < sorted.count && sorted[index + 1].isSupersetWithPrevious)
            exerciseCard(exercise, label: labels[index], isInSuperset: isInSuperset)
                .padding(.horizontal, 20)
        }
    }

    private func exerciseCard(_ exercise: Training.Exercise, label: String, isInSuperset: Bool) -> some View {
        CardView {
            VStack(alignment: .leading, spacing: 0) {
                if isInSuperset {
                    // Exercises of a superset are done one after another without rest.
                    Text("superset")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.apexOnAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.apexAccent))
                        .padding(.bottom, 6)
                }

                // Opens the workout with its description, video and muscles.
                NavigationLink {
                    TrainingWorkoutView(workoutId: exercise.workoutId, name: exercise.workoutName)
                        .topBarActions()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "\(label) \(exercise.workoutName.localized)")
                            .font(.headline)
                            .foregroundStyle(Color.primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if exercise.sets.contains(where: { recordSetIds.contains($0.id) }) {
                            NewRecordBadge()
                        }
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.apexPlain)
                .accessibilityIdentifier("exercise-link")
                .padding(.bottom, 10)

                let sets = exercise.sets.sorted { $0.order < $1.order }
                let numbers = sets.setNumbers
                // Sets over a distance (e.g. rowing) show the distance, duration and pace.
                let hasDistance = sets.contains { ($0.distanceMeters ?? 0) > 0 }
                // Any set can have a duration: a time column then, next to repetitions and weight.
                let hasDuration = !hasDistance && sets.contains { $0.durationSeconds != nil }
                if !sets.isEmpty {
                    setRow(Text("set"),
                           Text(hasDistance ? LocalizedStringKey("distance") : LocalizedStringKey("reps")),
                           Text("kg"), time: hasDuration ? Text("time") : nil, isHeader: true)
                }
                ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                    let number = numbers[index]
                    let isRecord = recordSetIds.contains(set.id)
                    Divider().overlay(Color.apexBorder)
                    setRow(
                        number.map { Text(verbatim: isRecord ? "\($0) 🏆" : "\($0)") }
                            // Drop set of the set above, done right after it.
                            ?? Text("\(Image(systemName: "arrow.turn.down.right")) \(Text("drop_set_short"))"),
                        Text(verbatim: set.distanceText(paceType: exercise.paceType)
                            ?? set.reps?.trimmingCharacters(in: .whitespaces).nilIfEmpty ?? "—"),
                        Text(verbatim: set.weight.map(Self.formatWeight) ?? "—"),
                        time: hasDuration ? Text(verbatim: set.durationSeconds.map(SetDuration.text) ?? "—") : nil,
                        isDropSet: number == nil
                    )
                }

                if let note = exercise.note, !note.isEmpty {
                    Text(verbatim: note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Row of the sets table: set number, repetitions, weight and the duration when sets have one.
    private func setRow(_ set: Text, _ reps: Text, _ weight: Text, time: Text? = nil, isHeader: Bool = false,
                        isDropSet: Bool = false) -> some View {
        HStack {
            (isDropSet ? set.font(.caption.weight(.semibold)).foregroundStyle(Color.apexMainColor) : set)
                .lineLimit(1)
                .fixedSize()
                .padding(.leading, isDropSet ? 8 : 0)
                .frame(width: 64, alignment: .leading)
            reps.frame(maxWidth: .infinity, alignment: .leading)
            weight.frame(width: 64, alignment: .trailing)
            if let time {
                time.frame(width: 64, alignment: .trailing)
            }
        }
        .font(isHeader ? .footnote.weight(.semibold) : .subheadline)
        .foregroundStyle(isHeader ? Color.secondary : Color.primary)
        .padding(.vertical, isHeader ? 6 : 9)
    }

    private static func formatWeight(_ weight: Decimal) -> String {
        AppNumber.text(weight, fractionDigits: 0...2)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// "🏆 Novi rekord" next to an exercise with a new record.
struct NewRecordBadge: View {
    var body: some View {
        Text("new_record_badge")
            .font(.caption.weight(.bold))
            .foregroundStyle(Color.apexOnAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.apexAccent))
            .fixedSize()
            .accessibilityIdentifier("new-record-badge")
    }
}

/// Celebration of the training's new records, e.g. "Novi rekord: Bench press 72,5 kg".
struct NewRecordBanner: View {
    let records: [TrainingRecords.NewRecord]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "🏆")
                .font(.largeTitle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(records) { record in
                    Text("new_record_celebration \(record.text)")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("new_record_celebration_hint")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.apexAccent.opacity(0.15))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.apexAccent.opacity(0.5), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("new-record-banner")
    }
}

/// Workout of an exercise in a training, loaded by its id.
struct TrainingWorkoutView: View {
    let workoutId: UUID
    let name: LocalizedText

    @State private var workout: Workout?
    @State private var isFailed = false

    var body: some View {
        Group {
            if let workout {
                WorkoutDetailView(workout: workout, canEdit: false, onSaved: { _ in })
            } else if isFailed {
                ContentUnavailableView("workout_not_available", systemImage: "dumbbell")
                    .navigationTitle(Text(verbatim: name.localized))
                    .navigationBarTitleDisplayMode(.inline)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.apexBackground)
                    .navigationTitle(Text(verbatim: name.localized))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task {
            guard workout == nil else { return }
            do {
                workout = try await Workout.load(id: workoutId)
            } catch {
                isFailed = true
            }
        }
    }
}

#Preview {
    NavigationStack {
        TrainingDetailView(training: Training(
            id: UUID(), name: "Upper body", date: .now, note: "Felt strong today.",
            isCompleted: true, completedAt: .now,
            client: .init(id: UUID(), firstName: "Ana", lastName: "Horvat"),
            exercises: [
                .init(id: UUID(), workoutId: UUID(),
                      workoutName: LocalizedText(translations: ["HR": "Bench press", "EN": "Bench press"]),
                      order: 0, note: "Slow eccentric",
                      sets: [.init(id: UUID(), order: 0, reps: "10", weight: 40),
                             .init(id: UUID(), order: 1, reps: "8", weight: 45)])
            ]))
    }
    .environmentObject(ToastManager())
    .environmentObject(AuthManager())
}
