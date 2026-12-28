import SwiftUI

struct AppointmentDetailsView: View {
    
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var toastManager: ToastManager
    @Environment(\.dismiss) private var dismiss
    
    let appointment: Appointment
    
    @State private var showCancelRequestDialog = false
    @State private var showCancelConfirmation = false
    @State private var errorMessage: String?
    
    @State private var cancelationComment: String = ""
    // Today's appointment: one session with its clients, opened after their trainings are loaded.
    @State private var sessionHistory: [Training]?
    @State private var isOpeningSession = false

    /// Only a coach runs trainings (not an administrator or the superadmin), on the day of an approved appointment.
    private var canOpenSession: Bool {
        authManager.hasRole(role: "Coach") && !appointment.clients.isEmpty &&
            appointment.status.name == "Approved" && Calendar.current.isDateInToday(appointment.startTime)
    }
    @FocusState private var isFocused: Bool
    
    var body: some View {
        
        ScrollView {
            VStack(spacing: 16) {
                
                // Header
                VStack(alignment: .leading, spacing: 4) {
                    Text("appointment")
                        .font(.title2.bold())
                    
                    Text("manage_appointment_details")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                
                // Top info card (like profile card)
                CardView {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color(.systemGray5))
                                .frame(width: 56, height: 56)
                            Image(systemName: "calendar")
                                .font(.system(size: 25, weight: .semibold))
                                .foregroundStyle(Color.apexAccentText)
                        }
                        
                        VStack(alignment: .leading, spacing: 6) {
                            Text(DateFormatter.dateWithDots.string(from: appointment.startTime))
                                .font(.headline)
                            
                            Text("date")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        
                        Spacer()
                    }
                }
                .padding(.horizontal, 20)
                
                HStack(spacing: 12) {
                    StatTileView(value: DateFormatter.dayName.string(from: appointment.startTime), label: "day")
                    StatTileView(value: appointment.timeSlot.description ?? "unknown_value", label: "time_slot")
                }
                .padding(.horizontal, 20)
                
                // Clients card (like settings list)
                CardView(title: "clients") {
                    VStack(spacing: 0) {
                        ForEach(appointment.clients) { client in
                            SettingsRowView(
                                icon: "person",
                                iconTint: Color.apexMainColor,
                                title: Text("\(client.firstName) \(client.lastName)"),
                                subtitle: nil,
                                showChevron: false,
                                person: (client.fullName, client.pictureUrl)
                            )
                            if client.id != appointment.clients.last?.id {
                                Divider().padding(.leading, 52)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                
                if canOpenSession {
                    CardView {
                        Button {
                            Task { await openSession() }
                        } label: {
                            SettingsRowView(
                                icon: "stopwatch",
                                iconTint: Color.apexMainColor,
                                title: Text("session_from_appointment"),
                                subtitle: Text("session_from_appointment_hint"),
                                showChevron: true
                            )
                        }
                        .buttonStyle(.apexPlain)
                        .disabled(isOpeningSession)
                    }
                    .padding(.horizontal, 20)
                }

                // Actions card
                
                if(!appointment.isCompleted){
                    CardView(title: "actions") {
                        VStack(spacing: 0) {
                            if(authManager.hasRole(role: "Client")){
                                Button {
                                    showCancelRequestDialog = true
                                } label: {
                                    SettingsRowView(
                                        icon: "paperplane",
                                        iconTint: Color.apexMainColor,
                                        title: Text("send_cancelation_request"),
                                        subtitle: Text("notify_coach_about_cancelation"),
                                        showChevron: true
                                    )
                                }
                                .buttonStyle(.apexPlain)
                            }
                            
                            if(!authManager.hasRole(role: "Client")){
                                Divider().padding(.leading, 52)
                                
                                Button(role: .destructive) {
                                    showCancelConfirmation = true
                                } label: {
                                    SettingsRowView(
                                        icon: "xmark.circle",
                                        iconTint: .red,
                                        title: Text("cancel_appointment"),
                                        subtitle: Text("cancel_appointment_info"),
                                        showChevron: true,
                                        titleColor: .red
                                    )
                                }
                                .buttonStyle(.apexPlain)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                
                Spacer(minLength: 12)
            }
            .padding(.bottom, 24)
        }
        .background(Color.apexBackground)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { sessionHistory != nil }, set: { if !$0 { sessionHistory = nil } })) {
            TrainingSessionFormView(clients: appointment.clients, history: sessionHistory ?? [])
        }
        .confirmationDialog("cancel_appointment_question", isPresented: $showCancelConfirmation) {
            Button("cancel_appointment", role: .destructive) {
                Task { await cancelAppointment() }
            }
            Button("keep", role: .cancel) {}
        } message: {
            Text("can_not_be_undone")
        }
        .sheet(isPresented: $showCancelRequestDialog) {
            VStack(spacing: 10) {
                
                Spacer()
                
                Text("confirm_your_action")
                    .font(.headline)
                
                Text("write_comment_for_cancelation")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                
                
                TextAreaView(placeholder: "cancelation_comment_placeholder",
                             text: $cancelationComment)
                
                if(authManager.hasRole(role: "Client")){
                    HStack {
                        Button {
                            Task { await sendCancelation() }
                            showCancelRequestDialog = false
                        } label: {
                            ButtonContentView("send_request", style: .textWithIcon(systemName: "paperplane"))
                        }
                    }
                }
            }
            .padding()
            .presentationDetents([.height(220)])
        }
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
        }
        .navigationBarBackButtonHidden(true)
    }
    
    private func sendCancelation() async {
        do {
            _ = try await sendCancelationRequest()
            toastManager.show("successfully_sent_cancelation_request", type: ToastType.success)
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    private func cancelAppointment() async {
        do {
            _ = try await cancelAppointmentRequest()
            toastManager.show("successfully_canceled_appointment", type: ToastType.success)
            DispatchQueue.main.asyncAfter(deadline: .now()) {
                dismiss()
            }
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: ToastType.error)
        }
    }
    
    private func cancelAppointmentRequest() async throws -> StatusResponse {
        let url = AppEnvironment.apiURL.appendingPathComponent("appointments/cancel/" + appointment.id.uuidString)
        
        let response: StatusResponse = try await APIClient.shared.request(url, method: .post, body: APIClient.emptyBody)
        
        return response;
    }
    
    private func sendCancelationRequest() async throws -> StatusResponse {
        let url = AppEnvironment.apiURL.appendingPathComponent("appointment-requests/cancelation/" + appointment.id.uuidString)
        
        let request = CancelationRequest(comment: cancelationComment)
        
        let response: StatusResponse = try await APIClient.shared.request(url, method: HTTPMethod.post, body: JSONEncoder().encode(request))
        
        return response;
    }

    /// The clients' trainings give "last time"; without them the session still opens.
    @MainActor
    private func openSession() async {
        isOpeningSession = true
        defer { isOpeningSession = false }
        sessionHistory = (try? await Training.loadAll()) ?? []
    }

}

#Preview {
    AppointmentDetailsView(
        appointment: Appointment(
            id: UUID(),
            startTime: Date.now,
            endTime: Calendar.current.date(byAdding: .minute, value: 60, to: .now)!,
            timeSlot: TimeSlot(
                id: UUID(),
                name: "Timeslot",
                description: "06:00 - 07:00"
            ),
            status: AppointmentStatus(
                id: UUID(),
                name: "approved",
                description: "approved_status"
            ),
            clients: [
                Client(
                    id: UUID(),
                    firstName: "Miki",
                    lastName: "Mikic",
                    email: "miki.mikic@mail.com",
                    phone: "+385911234567",
                    credits: 12,
                    bodyMeasurements: [],
                    lastCreditsIncrease: .now
                )
            ]
        )
    )
    .environmentObject(AuthManager())
    .environmentObject(ToastManager())

}
