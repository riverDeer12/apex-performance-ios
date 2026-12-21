//
//  TrainingsCalendarView.swift
//  ApexPerformance
//
//  A coach logged in with their own client profile: their trainings in a month
//  calendar (like the Calendar app) and the import of trainings from Excel or CSV.
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - Calendar logic

/// Days of a month laid out in weeks from Monday, as the Calendar app shows them.
enum TrainingCalendar {

    /// Monday-first calendar in the app's language and the device's time zone.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.locale = AppLanguage.locale
        calendar.timeZone = .current
        return calendar
    }

    /// The first day of the month the date is in.
    static func month(of date: Date, calendar: Calendar = calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    /// Weeks of the month: seven slots each, nil before the first and after the last day.
    static func weeks(of month: Date, calendar: Calendar = calendar) -> [[Date?]] {
        let first = self.month(of: month, calendar: calendar)
        guard let days = calendar.range(of: .day, in: .month, for: first) else { return [] }
        // Days before the 1st in its week (Monday = 0).
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var slots: [Date?] = Array(repeating: nil, count: leading)
        for day in days {
            slots.append(calendar.date(byAdding: .day, value: day - 1, to: first))
        }
        while slots.count % 7 != 0 { slots.append(nil) }
        return stride(from: 0, to: slots.count, by: 7).map { Array(slots[$0..<$0 + 7]) }
    }

    /// Short weekday names from Monday, e.g. "P U S Č P S N".
    static func weekdaySymbols(calendar: Calendar = calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    /// Entries of each day, keyed by the start of the day.
    static func byDay<T>(_ items: [T], date: (T) -> Date, calendar: Calendar = calendar) -> [Date: [T]] {
        Dictionary(grouping: items) { calendar.startOfDay(for: date($0)) }
            .mapValues { $0.sorted { date($0) < date($1) } }
    }
}

/// What a day of the calendar shows: an Apex training or a workout from another device.
enum CalendarEntry: Identifiable {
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

    var title: String {
        switch self {
        case .training(let training): training.name
        case .activity(let activity): activity.typeName
        }
    }

    /// Completed Apex trainings blue, planned orange, other devices green.
    var tint: Color {
        switch self {
        case .training(let training):
            training.isCompleted || training.isInProgress ? Color.apexAccent : .orange
        case .activity:
            .green
        }
    }
}

// MARK: - Month calendar

struct TrainingsMonthCalendar: View {
    let trainings: [Training]
    let activities: [ExternalActivity]
    @Binding var selectedDay: Date

    @State private var month = TrainingCalendar.month(of: .now)

    private let calendar = TrainingCalendar.calendar

    private var entriesByDay: [Date: [CalendarEntry]] {
        TrainingCalendar.byDay(trainings.map(CalendarEntry.training) + activities.map(CalendarEntry.activity),
                               date: \.date, calendar: calendar)
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.setLocalizedDateFormatFromTemplate("LLLL yyyy")
        return formatter.string(from: month).capitalized(with: AppLanguage.locale)
    }

    var body: some View {
        let entries = entriesByDay
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(verbatim: monthTitle)
                    .font(.title.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    show(month: -1)
                } label: {
                    Image(systemName: "chevron.left").frame(width: 40, height: 40)
                }
                .accessibilityLabel(Text("calendar_previous_month"))
                Button("calendar_today") {
                    withAnimation { month = TrainingCalendar.month(of: .now) }
                    selectedDay = calendar.startOfDay(for: .now)
                }
                .font(.subheadline.weight(.semibold))
                Button {
                    show(month: 1)
                } label: {
                    Image(systemName: "chevron.right").frame(width: 40, height: 40)
                }
                .accessibilityLabel(Text("calendar_next_month"))
            }
            .padding(.bottom, 8)

            HStack(spacing: 0) {
                ForEach(Array(TrainingCalendar.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                    Text(verbatim: symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 6)
            .accessibilityHidden(true)

            ForEach(Array(TrainingCalendar.weeks(of: month, calendar: calendar).enumerated()), id: \.offset) { _, week in
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { index, day in
                        if let day {
                            dayCell(day, weekend: index >= 5, entries: entries[day] ?? [])
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: 74)
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        // Swipe left or right for the next or previous month.
        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
            if abs(value.translation.width) > abs(value.translation.height) {
                show(month: value.translation.width < 0 ? 1 : -1)
            }
        })
        .accessibilityIdentifier("trainings-calendar")
    }

    private func show(month offset: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            month = calendar.date(byAdding: .month, value: offset, to: month) ?? month
        }
    }

    private func dayCell(_ day: Date, weekend: Bool, entries: [CalendarEntry]) -> some View {
        let isToday = calendar.isDateInToday(day)
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 3) {
                Text(verbatim: "\(calendar.component(.day, from: day))")
                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                    .foregroundStyle(isToday ? Color.white : weekend ? Color.secondary : Color.primary)
                    .frame(width: 32, height: 32)
                    .background {
                        if isToday {
                            Circle().fill(Color.red)
                        } else if isSelected {
                            Circle().fill(Color.primary.opacity(0.12))
                        }
                    }
                ForEach(entries.prefix(2)) { entry in
                    Text(verbatim: entry.title)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(entry.tint)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 4).fill(entry.tint.opacity(0.18)))
                }
                if entries.count > 2 {
                    Text(verbatim: "+\(entries.count - 2)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: accessibilityText(day, entries: entries)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibilityText(_ day: Date, entries: [CalendarEntry]) -> String {
        let date = day.formatted(Date.FormatStyle(date: .complete).locale(AppLanguage.locale))
        return ([date] + entries.map(\.title)).joined(separator: ", ")
    }
}

// MARK: - Import

/// Answer of POST trainings/import.
struct TrainingImportResult: Decodable, Equatable {
    struct Issue: Decodable, Equatable, Identifiable {
        let rowNumber: Int
        let training: String
        let exercise: String
        let reason: String

        var id: String { "\(rowNumber)-\(exercise)-\(reason)" }
    }

    let createdTrainingsCount: Int
    let skippedTrainingsCount: Int
    let issues: [Issue]
}

enum TrainingImport {
    /// Excel and CSV; Numbers files are offered too, so the app can say how to export them.
    static let xlsx = UTType("org.openxmlformats.spreadsheetml.sheet") ?? .spreadsheet
    static let numbers = UTType("com.apple.iwork.numbers.numbers") ?? .spreadsheet
    static let pickerTypes: [UTType] = [xlsx, .commaSeparatedText, numbers]

    enum FileKind: Equatable {
        case excel, csv, numbers, unsupported
    }

    static func kind(of fileName: String) -> FileKind {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "xlsx": .excel
        case "csv": .csv
        case "numbers": .numbers
        default: .unsupported
        }
    }

    /// Sends the file; the API answers with what it imported and which rows it left out.
    @MainActor
    static func upload(data: Data, fileName: String) async throws -> TrainingImportResult {
        let boundary = "Boundary-\(UUID().uuidString)"
        let contentType = kind(of: fileName) == .csv
            ? "text/csv"
            : "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        let safeName = fileName.replacingOccurrences(of: "\"", with: "")
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(contentType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let response = try await APIClient.shared.requestData(
            AppEnvironment.apiURL.appendingPathComponent("trainings/import"),
            method: .post,
            body: body,
            headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"]
        )
        return try APIClient.decoder.decode(TrainingImportResult.self, from: response)
    }

    /// The Excel template, saved where it can be shared or opened in Numbers or Excel.
    @MainActor
    static func downloadTemplate() async throws -> URL {
        let data = try await APIClient.shared.requestData(
            AppEnvironment.apiURL.appendingPathComponent("trainings/import/template"))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Apex_predlozak_treninzi.xlsx")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// The API's message for a file it can't read ("1001 Nedostaju stupci: Trening."), without the code.
    static func message(of error: Error) -> String? {
        guard case ApiError.validation(let response) = error else { return nil }
        let text = response.errors?.values.flatMap { $0 }.first ?? response.message
        let parts = text.split(separator: " ", maxSplits: 1)
        guard parts.count == 2, Int(parts[0]) != nil else { return nil }
        return String(parts[1])
    }
}

/// Import of own trainings: the template, the file and the result.
struct TrainingImportSheet: View {
    var onImported: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var showsPicker = false
    @State private var isWorking = false
    @State private var templateURL: URL?
    @State private var result: TrainingImportResult?
    @State private var errorText: String?
    @State private var showsNumbersHelp = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("training_import_intro")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Button {
                        showsPicker = true
                    } label: {
                        Text("training_import_choose_file")
                    }
                    .buttonStyle(ApexPrimaryButtonStyle(systemImage: "square.and.arrow.down"))
                    .disabled(isWorking)
                    .accessibilityIdentifier("training-import-choose")

                    templateCard

                    if isWorking {
                        ProgressView().frame(maxWidth: .infinity)
                    }

                    if let errorText {
                        Label {
                            Text(verbatim: errorText)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        }
                        .font(.subheadline)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .apexCardBackground()
                    }

                    if let result {
                        resultCard(result)
                    }
                }
                .padding(20)
            }
            .background(Color.apexBackground)
            .navigationTitle(Text("training_import_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showsPicker, allowedContentTypes: TrainingImport.pickerTypes) { picked in
                if case .success(let url) = picked {
                    Task { await importFile(url) }
                }
            }
            .alert("training_import_numbers_title", isPresented: $showsNumbersHelp) {
                Button("close", role: .cancel) {}
            } message: {
                Text("training_import_numbers_help")
            }
        }
    }

    private var templateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("training_import_template_title")
                .apexSectionTitle()
            Text("training_import_template_text")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let templateURL {
                ShareLink(item: templateURL) {
                    Label("training_import_template_share", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                }
                .accessibilityIdentifier("training-import-template-share")
            } else {
                Button {
                    Task { await loadTemplate() }
                } label: {
                    Label("training_import_template_download", systemImage: "tablecells")
                        .font(.subheadline.weight(.semibold))
                }
                .disabled(isWorking)
                .accessibilityIdentifier("training-import-template")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .apexCardBackground()
    }

    private func resultCard(_ result: TrainingImportResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("training_import_created \(result.createdTrainingsCount)")
                    .font(.headline)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            if result.skippedTrainingsCount > 0 {
                Text("training_import_skipped \(result.skippedTrainingsCount)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(result.issues) { issue in
                VStack(alignment: .leading, spacing: 2) {
                    Text("training_import_row \(issue.rowNumber)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                    Text(verbatim: [issue.training, issue.exercise].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption.weight(.semibold))
                    Text(verbatim: issue.reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .apexCardBackground()
        .accessibilityIdentifier("training-import-result")
    }

    @MainActor
    private func loadTemplate() async {
        isWorking = true
        defer { isWorking = false }
        do {
            templateURL = try await TrainingImport.downloadTemplate()
        } catch {
            errorText = mapError(error)
        }
    }

    @MainActor
    private func importFile(_ url: URL) async {
        errorText = nil
        result = nil

        switch TrainingImport.kind(of: url.lastPathComponent) {
        case .numbers:
            showsNumbersHelp = true
            return
        case .unsupported:
            errorText = String(localized: "training_import_unsupported")
            return
        case .excel, .csv:
            break
        }

        isWorking = true
        defer { isWorking = false }

        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            let imported = try await TrainingImport.upload(data: data, fileName: url.lastPathComponent)
            result = imported
            if imported.createdTrainingsCount > 0 {
                onImported()
            }
        } catch {
            errorText = TrainingImport.message(of: error) ?? mapError(error)
        }
    }
}
