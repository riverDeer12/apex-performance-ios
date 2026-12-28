import SwiftUI

struct AppointmentRequestsView: View {
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var toastManager: ToastManager
    
    @State private var requests: [AppointmentRequest] = []
    // Clients see all requests they sent, with status.
    @State private var sentRequests: [SentAppointmentRequest] = []
    @State private var isInitialLoading = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    
                    // Header
                    VStack(alignment: .leading, spacing: 4) {
                        Text("appointment_requests")
                            .font(.title.bold())
                        (isClient ? Text("my_requests_subtitle") : Text("manage_client_requests"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    
                    if isClient {
                        sentRequestsCard
                    } else {
                        // Content card
                        CardView {
                            if requests.isEmpty, !isInitialLoading {
                                EmptyStateView(systemImage: "tray", message: "no_requests_to_answer")
                            } else {
                                VStack(spacing: 0) {
                                    ShowMoreForEach(items: requests) { request in
                                        NavigationLink {
                                            AppointmentRequestDetailsView(request: request)
                                                .topBarActions()
                                        } label: {
                                            requestRow(request)
                                        }
                                        .buttonStyle(.apexPlain)
                                    
                                        if request.id != requests.last?.id {
                                            Divider().padding(.leading, 52)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color.apexBackground)
            .overlay {
                if isInitialLoading && requests.isEmpty && sentRequests.isEmpty {
                    ProgressView()
                }
            }
            .refreshable {
                await loadData(showInitialSpinner: false)
            }
            .task {
                await loadData(showInitialSpinner: true)
            }
            .onAppear {
                if hasLoaded {
                    Task {
                        await loadData(showInitialSpinner: false)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .topBarActions(isTabRoot: true)
        }
    }
    
    private var isClient: Bool {
        authManager.hasRole(role: "Client")
    }
    
    private var sentRequestsCard: some View {
        CardView {
            if sentRequests.isEmpty, !isInitialLoading {
                EmptyStateView(systemImage: "tray", message: "no_sent_requests")
            } else {
                VStack(spacing: 0) {
                    ShowMoreForEach(items: sentRequests) { request in
                        sentRequestRow(request)
                        
                        if request.id != sentRequests.last?.id {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
    }
    
    private func sentRequestRow(_ request: SentAppointmentRequest) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(requestColor(for: request.type.name).opacity(0.15))
                    .frame(width: 34, height: 34)
                
                Image(systemName: requestIcon(for: request.type.name))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(requestColor(for: request.type.name))
                    .accessibilityHidden(true)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(requestTypeTitle(for: request.type.name))
                        .font(.subheadline.weight(.semibold))
                    
                    Spacer(minLength: 4)
                    
                    let status = statusStyle(for: request.status.name)
                    BadgeView(text: status.title, color: status.color)
                }
                
                Text(DateFormatter.dateWithDots.string(from: request.appointment.startTime)
                     + " · " + (request.appointment.timeSlot.description ?? ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                
                if !request.comment.isEmpty {
                    Text(request.comment)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                
                HStack(spacing: 4) {
                    Text("sent_at")
                    Text(DateFormatter.dateAndTimeWithDots.string(from: request.createdAt))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
    }
    
    private func requestTypeTitle(for typeName: String) -> LocalizedStringKey {
        switch typeName.lowercased() {
        case "cancelationrequest": return "cancelation-request"
        case "joinrequest": return "join-request"
        case "newappointment": return "new_appointment_request"
        default: return LocalizedStringKey(typeName)
        }
    }
    
    // Status names from the API (BusinessStatuses).
    private func statusStyle(for statusName: String) -> (title: LocalizedStringKey, color: Color) {
        switch statusName.lowercased() {
        case "approved": return ("request_status_approved", .green)
        case "declined": return ("request_status_declined", .red)
        case "canceled", "cancelled": return ("request_status_canceled", .gray)
        case "inprogress": return ("request_status_in_progress", Color.apexMainColor)
        default: return ("request_status_pending", .orange)
        }
    }
    
    private func requestRow(_ request: AppointmentRequest) -> some View {
        VStack(spacing: 0) {
            
            let title = authManager.hasRole(role: "Client") ?
            request.type.description.lowercased() : request.sender.fullName
            
            let subtitle = authManager.hasRole(role: "Client") ?
            DateFormatter.dateWithDots.string(from: request.appointment.startTime) + " - " +
            (request.appointment.timeSlot.description ?? "") :
                request.type.description.lowercased()
 
            SettingsRowView(
                icon: requestIcon(for: request.type.name),
                iconTint: requestColor(for: request.type.name),
                title: Text(LocalizedStringKey(title)),
                subtitle: Text(LocalizedStringKey(subtitle)),
                showChevron: true,
                // Staff see who sent it; a client sees the type (their own requests).
                person: authManager.hasRole(role: "Client") ? nil : (request.sender.fullName, request.sender.pictureUrl)
            )
            
            if !request.comment.isEmpty {
                HStack {
                    Text(request.comment)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.leading, 46)
                        .padding(.trailing, 12)
                        .padding(.top, 4)
                    Spacer()
                }
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }
    
    private func requestIcon(for typeName: String) -> String {
        switch typeName.lowercased() {
        case "cancelationrequest":
            return "calendar.badge.minus"
        case "joinrequest":
            return "person.badge.plus"
        case "newappointment":
            return "calendar.badge.plus"
        default:
            return "questionmark.circle"
        }
    }
    
    private func requestColor(for typeName: String) -> Color {
        switch typeName.lowercased() {
        case "cancelationrequest":
            return .red
        default:
            return Color.apexMainColor
        }
    }
    
    private func loadData(showInitialSpinner: Bool) async {
        guard !hasLoaded || !showInitialSpinner else { return }
        
        if showInitialSpinner {
            isInitialLoading = true
        }
        
        defer {
            isInitialLoading = false
            hasLoaded = true
        }
        
        do {
            if isClient {
                let url = AppEnvironment.apiURL.appendingPathComponent("appointment-requests")
                let response: [SentAppointmentRequest] = try await APIClient.shared.request(url)
                
                // New appointment requests come from a separate endpoint. If it
                // fails, the other requests are still shown.
                let myRequestsURL = AppEnvironment.apiURL.appendingPathComponent("appointments/my-requests")
                let newAppointments: [MyAppointmentRequest]? = try? await APIClient.shared.request(myRequestsURL)
                
                sentRequests = (response + (newAppointments ?? []).map(SentAppointmentRequest.init(newAppointment:)))
                    .sorted { $0.createdAt > $1.createdAt }
            } else {
                requests = try await fetchAppointmentRequests()
            }
        } catch let error where error.isCancellation {
            return
        } catch {
            errorMessage = mapError(error)
            toastManager.show(LocalizedStringKey(errorMessage!), type: .error)
        }
    }
    
    private func fetchAppointmentRequests() async throws -> [AppointmentRequest] {
        let url = AppEnvironment.apiURL.appendingPathComponent("appointment-requests/pending")
        let response: [AppointmentRequest] = try await APIClient.shared.request(url)
        return response
    }
}

#Preview("Request List") {
    AppointmentRequestsView()
        .environmentObject(AuthManager())
        .environmentObject(ToastManager())
}

