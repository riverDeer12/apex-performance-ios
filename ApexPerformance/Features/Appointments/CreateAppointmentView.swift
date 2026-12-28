import SwiftUI

extension ISO8601DateFormatter {
    static let shared = ISO8601DateFormatter()
}

struct CreateAppointmentView: View {
    
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var toastManager: ToastManager
    @Environment(\.dismiss) private var dismiss  // Environment dismiss to close view
    
    @State private var errorMessage: String? = nil
    
    // Form values
    @State var startTime: Date = .now
    @State var endTime: Date = .now
    @State var selectedDay: Date = .now
    @State var selectedTimeSlot: UUID? = nil
    @State var selectedAppointmentType: UUID? = nil
    @State var selectedClients: [UUID] = []
    @State var selectedCoachId: UUID? = nil
    @State var selectedClientId: UUID? = nil
    @State var selectedCoaches: [UUID] = []
    
    // Data
    @State var timeSlots: [TimeSlot] = []
    @State var clients: [Client] = []
    @State var coaches: [Coach] = []
    @State var appointmentTypes: [CatalogData] = []
    // Appointments the logged client is already in; those slots can't be booked again.
    @State private var myAppointmentIds: Set<UUID> = []
    
    // Loading flags
    @State private var isSaving: Bool = false
    @State private var isLoadingTimeSlots: Bool = false
    @State private var isLoadingAppointmentTypes: Bool = false
    @State private var isLoadingClients: Bool = false
    @State private var isLoadingCoaches: Bool = false
    
    var body: some View {
        ZStack {
            Form {
                DatePicker(
                    "select_day",
                    selection: $selectedDay,
                    in: getStartDate()...,
                    displayedComponents: [.date]
                )
                .datePickerStyle(.compact)
                .onChange(of: selectedDay) { _, newValue in
                    Task {
                        await loadTimeSlots(for: newValue)
                    }
                }
                
                if !authManager.hasRole(role: "Coach"){
                    Section {
                        if isLoadingCoaches {
                            ProgressView("loading_coaches")
                        }
                        
                        Picker("select_coaches", selection: $selectedCoachId) {
                            Text("select_value").tag(nil as UUID?)
                            
                            ForEach(coaches) { coach in
                                Text(coach.fullName).tag(coach.id as UUID?)
                            }
                        }
                        .disabled(isLoadingCoaches || coaches.isEmpty)
                        .onChange(of: selectedCoachId) { _, newValue in
                            selectedCoaches = newValue.map { [$0] } ?? []
                            Task { await loadTimeSlots(for: selectedDay) }
                        }
                    }
                }

                Section {
                    if isLoadingTimeSlots {
                        ProgressView("loading_time_slots")
                    }
                    
                    // Time slots as chips, taken ones can be joined.
                    timeSlotChips
                        .disabled(isLoadingTimeSlots)
                        .onChange(of: timeSlots) { _, timeSlots in
                        if timeSlots.count == 1 {
                            selectedTimeSlot = timeSlots.first?.id
                        } else if timeSlots.isEmpty {
                            selectedTimeSlot = nil
                        }
                    }
                } header: {
                    Text("select_time_slot")
                }
                
                Section{
                    if isLoadingAppointmentTypes {
                        ProgressView("loading_appointment_types")
                    }
                    
                    Picker("select_appointment_type", selection: $selectedAppointmentType) {
                        Text("select_value").tag(nil as UUID?)
                        ForEach(appointmentTypes, id: \.self.id) { appointmentType in
                            Text(LocalizedStringKey(appointmentType.description.lowercased()))
                                .tag(Optional(appointmentType.id))
                        }
                    }
                    .disabled(isLoadingAppointmentTypes)
                }
                
                if(!authManager.hasRole(role: "Client")){
                    Section("select_clients") {
                        if isLoadingClients {
                            ProgressView("loading_clients")
                        }
                        
                        ShowMoreForEach(items: clients) { client in
                            Toggle(isOn: Binding(
                                get: { selectedClients.contains(client.id) },
                                set: { isOn in
                                    if isOn { selectedClients.append(client.id) }
                                    else { selectedClients.removeAll { $0 == client.id } }
                                }
                            )) {
                                UserNameLabel(name: client.fullName, pictureUrl: client.pictureUrl)
                            }
                        }
                    }
                    .disabled(isLoadingClients || clients.isEmpty)
                }
                
                Section {
                    Button {
                        Task { await createAppointment() }
                    } label: {
                        Text(confirmButtonTitle)
                    }
                    .buttonStyle(ApexPrimaryButtonStyle())
                    .disabled(!canCreateAppointment)
                    .opacity(canCreateAppointment ? 1 : 0.5)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("confirm-booking-button")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.apexBackground)
            if isSaving {
                Color.black.opacity(0.25).ignoresSafeArea()
                ProgressView()
                    .scaleEffect(1.3)
                    .progressViewStyle(CircularProgressViewStyle())
            }
        }
        .navigationTitle("new_appointment")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.backward")
                        .foregroundStyle(Color.apexAccentText)
                        .accessibilityLabel(Text("back"))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await createAppointment() }
                } label: {
                    if isSaving {
                        ProgressView()
                            .scaleEffect(0.9)
                    } else {
                        Image(systemName: sendsJoinRequest ? "person.line.dotted.person" : "checkmark")
                            .foregroundStyle(Color.apexAccentText)
                        
                    }
                }
                .disabled(!canCreateAppointment)
                .buttonStyle(.apexPlain)
            }
        }
        .navigationBarBackButtonHidden(true)
        .task {
            await loadInitialData()
        }
    }
    
    @MainActor
    private func loadInitialData() async {
        // Clients book from tomorrow: the picker shows tomorrow, so the slots
        // must be for tomorrow too (before, today's were loaded, e.g. none
        // on a Sunday while the picker showed Monday).
        if selectedDay < getStartDate() {
            selectedDay = getStartDate()
        }
        await withTaskGroup(of: Void.self) { group in
            
            if authManager.hasRole(role: "Coach"){
                group.addTask {
                    await setCurrentCoach()
                }
            } else {
                group.addTask { await loadCoaches() }
            }
            
            if authManager.hasRole(role: "Client"){
                group.addTask {
                    await setCurrentClient()
                }
                group.addTask {
                    await loadMyAppointments()
                }
            } else {
                group.addTask { await loadClients() }
            }
            
            
            group.addTask { await loadAppointmentTypes() }
        }
    }
    
    private func loadTimeSlots(for day: Date) async {
        isLoadingTimeSlots = true
        defer { isLoadingTimeSlots = false }
        
        do {
            let url = AppEnvironment.apiURL.appendingPathComponent("time-slots/available")
            
            let dayString = DateManager.apiDateFormatter.string(from: day)
            
            let request = GetTimeSlotsRequest(coaches: selectedCoaches, day: dayString)
            
        
            let response: [TimeSlot] = try await APIClient.shared.request(url, method: HTTPMethod.post, body: JSONEncoder().encode(request))
                        
            timeSlots = response.map {
                TimeSlot(
                    id: $0.id,
                    name: $0.name,
                    day: $0.day,
                    startTime: $0.startTime,
                    endTime: $0.endTime,
                    isTaken: $0.isTaken,
                    appointmentId: $0.appointmentId
                )
            }
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    @MainActor
    private func setCurrentCoach() async {
        isLoadingCoaches = true
        defer { isLoadingCoaches = false }
        
        do {
            let url = AppEnvironment.apiURL.appendingPathComponent("coaches/current-coach")
            let response: Coach = try await APIClient.shared.request(url)
            
            selectedCoachId = response.id
            selectedCoaches = [response.id]
            
            coaches = [response]
            
            await loadTimeSlots(for: selectedDay)
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    @MainActor
    private func setCurrentClient() async {
        isLoadingClients = true
        defer { isLoadingClients = false }
        
        do {
            let url = AppEnvironment.apiURL.appendingPathComponent("clients/current-client")
            let response: Client = try await APIClient.shared.request(url)
            
            selectedClientId = response.id
            selectedClients = [response.id]
            
            clients = [response]
            
            await loadTimeSlots(for: selectedDay)
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    @MainActor
    private func loadMyAppointments() async {
        guard authManager.hasPermission(permission: Permissions.canGetAppointments) else { return }
        // Optional: without it the API still refuses a second join request.
        let url = AppEnvironment.apiURL.appendingPathComponent("appointments")
        guard let response: AppointmentsStatus = try? await APIClient.shared.request(url) else { return }
        let appointments = response.approvedAppointments + response.pendingAppointments + response.inProgressAppointments
        myAppointmentIds = Set(appointments.map(\.id))
    }

    private func isMine(_ timeSlot: TimeSlot) -> Bool {
        guard let appointmentId = timeSlot.appointmentId else { return false }
        return myAppointmentIds.contains(appointmentId)
    }

    private func loadCoaches() async {
        isLoadingCoaches = true
        defer { isLoadingCoaches = false }
        
        do {
            
            let urlPrefix = authManager.hasRole(role: "Client") ? "client" : "all"
            
            let url = AppEnvironment.apiURL.appendingPathComponent("coaches/" + urlPrefix)
            
            let response: [Coach] = try await APIClient.shared.request(url)
            
            coaches = response.map {
                Coach(
                    id: $0.id,
                    firstName: $0.firstName,
                    lastName: $0.lastName,
                    email: $0.email,
                    phone: $0.phone,
                    pictureUrl: $0.pictureUrl
                )
            }
            if selectedCoachId == nil, let firstCoach = coaches.first {
                selectedCoachId = firstCoach.id
                selectedCoaches = [firstCoach.id]
            }
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    private func loadClients() async {
        isLoadingClients = true
        defer { isLoadingClients = false }
        
        do {
            let url = AppEnvironment.apiURL.appendingPathComponent("clients")
            let response: [Client] = try await APIClient.shared.request(url)
            
            clients = response.map {
                Client(
                    id: $0.id,
                    firstName: $0.firstName,
                    lastName: $0.lastName,
                    email: $0.email,
                    phone: $0.phone,
                    credits: $0.credits,
                    bodyMeasurements: $0.bodyMeasurements,
                    lastCreditsIncrease: $0.lastCreditsIncrease,
                    pictureUrl: $0.pictureUrl
                )
            }
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    private func loadAppointmentTypes() async {
        isLoadingAppointmentTypes = true
        defer { isLoadingAppointmentTypes = false }
        
        do {
            let url = AppEnvironment.apiURL.appendingPathComponent("appointment-types")
            let response: [CatalogData] = try await APIClient.shared.request(url)
            
            appointmentTypes = response.map {
                CatalogData(
                    id: $0.id,
                    name: $0.name,
                    description: $0.description
                )
            }
            if selectedAppointmentType == nil, let firstType = appointmentTypes.first {
                selectedAppointmentType = firstType.id
            }
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    private func getStartDate() -> Date {
        let today = Date.now
        
        let tomorrow = Calendar.current.startOfDay(
            for: Calendar.current.date(byAdding: .day, value: 1, to: Date.now) ?? Date.now
        )
        
        return authManager.hasRole(role: "Client") ? tomorrow : today
    }
    
    private var timeSlotChips: some View {
        Group {
            if timeSlots.isEmpty {
                Text("no_time_slots")
                    .foregroundStyle(.secondary)
            } else {
                // Free slots two in a row; a taken slot takes the whole row
                // so the names of clients already in it fit under the time.
                VStack(spacing: 8) {
                    ForEach(timeSlotRows, id: \.first?.id) { row in
                        HStack(spacing: 8) {
                            ForEach(row) { timeSlot in
                                timeSlotChip(timeSlot)
                            }
                            if row.count == 1 && row[0].isTaken != true {
                                Color.clear.frame(maxWidth: .infinity, minHeight: 1)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
    
    /// Slots in rows, keeping their order: taken slots alone, free ones in pairs.
    private var timeSlotRows: [[TimeSlot]] {
        var rows: [[TimeSlot]] = []
        var pending: [TimeSlot] = []
        
        for timeSlot in timeSlots {
            if timeSlot.isTaken == true {
                if !pending.isEmpty { rows.append(pending); pending = [] }
                rows.append([timeSlot])
            } else {
                pending.append(timeSlot)
                if pending.count == 2 { rows.append(pending); pending = [] }
            }
        }
        if !pending.isEmpty { rows.append(pending) }
        return rows
    }
    
    private func timeSlotChip(_ timeSlot: TimeSlot) -> some View {
        let isSelected = selectedTimeSlot == timeSlot.id
        let isOwnAppointment = isMine(timeSlot)
        let (time, clients) = Self.splitTimeSlotName(timeSlot.name ?? timeSlot.description ?? "—")
        
        return Button {
            selectedTimeSlot = isSelected ? nil : timeSlot.id
        } label: {
            VStack(spacing: 3) {
                Text(verbatim: time)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if isOwnAppointment {
                    Label("already_in_appointment", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.apexAccentText)
                }
                
                if timeSlot.isTaken == true, let clients {
                    // Clients already in the appointment, it can be joined.
                    Label {
                        Text(verbatim: clients)
                            .multilineTextAlignment(.center)
                    } icon: {
                        Image(systemName: "person.2.fill")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isSelected ? Color.apexOnAccent.opacity(0.8) : Color.secondary)
                }
            }
            .foregroundStyle(isSelected ? Color.apexOnAccent : Color.primary)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.apexAccent : Color.primary.opacity(0.06))
            )
        }
        .buttonStyle(.apexPlain)
        // The client is already in this appointment.
        .disabled(isOwnAppointment)
        .opacity(isOwnAppointment ? 0.6 : 1)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    
    /// "6:15 - 7:15 (Ana Horvat)" -> ("6:15 - 7:15", "Ana Horvat").
    private static func splitTimeSlotName(_ name: String) -> (time: String, clients: String?) {
        guard let open = name.firstIndex(of: "("), name.hasSuffix(")") else {
            return (name, nil)
        }
        let time = name[..<open].trimmingCharacters(in: .whitespaces)
        let clients = name[name.index(after: open)..<name.index(before: name.endIndex)]
            .trimmingCharacters(in: .whitespaces)
        return (time.isEmpty ? name : time, clients.isEmpty ? nil : clients)
    }
    
    private var canCreateAppointment: Bool {
        selectedTimeSlot != nil &&
        !(timeSlots.first { $0.id == selectedTimeSlot }.map(isMine) ?? false) &&
        !selectedClients.isEmpty &&
        !selectedCoaches.isEmpty &&
        !isSaving
    }
    
    private var isSelectedTimeSlotTaken: Bool {
        guard let selectedTimeSlot = selectedTimeSlot,
              let timeSlot = timeSlots.first(where: { $0.id == selectedTimeSlot }) else {
            return false
        }
        return timeSlot.isTaken ?? false
    }
    
    // Only clients ask to join a taken slot. Staff create the appointment
    // as usual and the API adds the clients to the existing one.
    private var sendsJoinRequest: Bool {
        isSelectedTimeSlotTaken && authManager.hasRole(role: "Client")
    }
    
    private var confirmButtonTitle: LocalizedStringKey {
        if sendsJoinRequest { return "join_appointment" }
        if isSelectedTimeSlotTaken { return "add_to_appointment" }
        return "confirm_booking"
    }
    
    private func createAppointment() async {
        do {
            if sendsJoinRequest {
                _ = try await joinExistingAppointment()
                toastManager.show(LocalizedStringKey("successfully_joined_appointment"), type: ToastType.success)
            } else {
                let addsToExisting = isSelectedTimeSlotTaken
                _ = try await sendNewAppointmentToApi()
                toastManager.show(
                    addsToExisting ? "clients_added_to_appointment" : "successfully_created_appointment",
                    type: ToastType.success
                )
            }
            dismiss()
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    private func sendNewAppointmentToApi() async throws -> StatusResponse {
        guard let selectedTimeSlot = selectedTimeSlot,
              let timeSlot = timeSlots.first(where: { $0.id == selectedTimeSlot }) else {
            throw NSError(domain: "CreateAppointmentView", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid or missing time slot"])
        }
        
        let calendar = Calendar.current
        let selectedDayComponents = calendar.dateComponents([.year, .month, .day], from: selectedDay)
        
        func dateFrom(dayComponents: DateComponents, timeString: String) -> Date? {
            let timeFormatter = DateFormatter()
            // Fixed format, also with the 12-hour clock set on the phone.
            timeFormatter.locale = Locale(identifier: "en_US_POSIX")
            timeFormatter.dateFormat = "HH:mm:ss"
            
            guard let timeDate = timeFormatter.date(from: timeString) else {
                return nil
            }
            
            let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: timeDate)
            
            var combinedComponents = DateComponents()
            combinedComponents.year = dayComponents.year
            combinedComponents.month = dayComponents.month
            combinedComponents.day = dayComponents.day
            combinedComponents.hour = timeComponents.hour
            combinedComponents.minute = timeComponents.minute
            combinedComponents.second = timeComponents.second
            
            return calendar.date(from: combinedComponents)
        }
        
        guard let startTimeDate = dateFrom(dayComponents: selectedDayComponents, timeString: timeSlot.startTime ?? ""),
              let endTimeDate = dateFrom(dayComponents: selectedDayComponents, timeString: timeSlot.endTime ?? "") else {
            throw NSError(domain: "CreateAppointmentView", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to parse time slot start or end time"])
        }
        
        let url = AppEnvironment.apiURL.appendingPathComponent("appointments")
        
        let isoFormatter = ISO8601DateFormatter()
        
        let request = CreateAppointmentRequest(
            type: selectedAppointmentType!,
            timeSlot: selectedTimeSlot,
            clients: selectedClients,
            coaches: selectedCoaches,
            startTime: isoFormatter.string(from: startTimeDate),
            endTime: isoFormatter.string(from: endTimeDate)
        )
        
        let response: StatusResponse = try await APIClient.shared.request(url, method: HTTPMethod.post, body: JSONEncoder().encode(request))
                
        return response;
    }
    
    private func joinExistingAppointment() async throws -> StatusResponse {
        guard let selectedTimeSlot = selectedTimeSlot,
              let timeSlot = timeSlots.first(where: { $0.id == selectedTimeSlot }),
              let appointmentId = timeSlot.appointmentId else {
            throw NSError(domain: "CreateAppointmentView", code: 3, userInfo: [NSLocalizedDescriptionKey: "Invalid or missing appointment ID"])
        }
        
        let url = AppEnvironment.apiURL.appendingPathComponent("appointment-requests/join/\(appointmentId)")
        
        let response: StatusResponse = try await APIClient.shared.request(url, method: .post, body: APIClient.emptyBody)
        
        return response
    }
}

