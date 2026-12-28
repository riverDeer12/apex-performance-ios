//
//  LoginView.swift
//  ApexPerformance
//
//  Created by Milan Trbojevic on 16.12.2025..
//

import SwiftUI


struct LoginView: View {
    
    @EnvironmentObject var authManager: AuthManager
    
    @State private var username = ""
    @State private var password = ""
    
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var isLoading = false
    @State private var isPasswordVisible = false
    @State private var showForgotPassword = false
    // A coach's first login, kept while they choose how to log in.
    @State private var coachLogin: LoginResponse?
    @State private var showProfileChoice = false
    
    @FocusState private var focusedField: Field?
    enum Field { case username, password }
    
    var body: some View {
        
        GeometryReader { geo in
            
            ScrollView {
                VStack {
                    Spacer(minLength: 0)
                    
                    VStack(spacing: 20) {
                        
                        Image("logo")
                            .resizable()
                            .scaledToFit()
                            // The logo artwork has wide transparent margins, so its frame is larger.
                            .frame(
                                maxWidth: geo.size.width * 0.9,
                                maxHeight: geo.size.height * 0.22
                            )
                        
                        if authManager.sessionExpired {
                            Label("session_expired", systemImage: "clock.badge.exclamationmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                                .multilineTextAlignment(.center)
                                .padding(12)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color.orange.opacity(0.12))
                                )
                                .accessibilityIdentifier("session-expired-message")
                        }
                        
                        VStack(spacing: 30) {
                            
                            TextField("username", text: $username)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.emailAddress)
                                .padding()
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color(.systemBackground))
                                        .shadow(radius: 3)
                                )
                                .focused($focusedField, equals: .username)
                                .submitLabel(.next)
                                .onSubmit { focusedField = .password }
                                .disabled(isLoading)
                                .accessibilityIdentifier("login-username")
                            
                            HStack {
                                Group {
                                    if isPasswordVisible {
                                        TextField("password", text: $password)
                                    } else {
                                        SecureField("password", text: $password)
                                    }
                                }
                                .textContentType(.password)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .focused($focusedField, equals: .password)
                                .submitLabel(.go)
                                .disabled(isLoading)
                                .accessibilityIdentifier("login-password")
                                
                                Button {
                                    isPasswordVisible.toggle()
                                } label: {
                                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                        .foregroundColor(.apexMainColor)
                                        .accessibilityLabel(Text(isPasswordVisible ? "Hide password" : "Show password"))
                                }
                                .disabled(isLoading)
                            }
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(.systemBackground))
                                    .shadow(radius: 3)
                            )
                            
                            if showError {
                                // E.g. wrong username or password, or too many attempts.
                                Label(errorMessage, systemImage: "exclamationmark.circle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.red)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .accessibilityIdentifier("login-error")
                            }
                            
                            Button {
                                Task {
                                    isLoading = true
                                    showError = false
                                    focusedField = nil
                                    defer { isLoading = false }
                                    
                                    do {
                                        let response = try await authManager.sendLoginRequest(
                                            username: username,
                                            password: password
                                        )

                                        // A coach chooses: as a coach or as a client.
                                        if response.needsProfileChoice {
                                            coachLogin = response
                                            showProfileChoice = true
                                        } else {
                                            completeLogin(token: response.token)
                                        }
                                    } catch {
                                        errorMessage = mapError(error)
                                        #if DEBUG
                                        print(error)
                                        #endif
                                        showError = true
                                    }
                                }
                            } label: {
                                ZStack {
                                    // Hidden content to preserve button size
                                    HStack {
                                        Text("login")
                                            .fontWeight(.semibold)
                                        Image(systemName: "arrow.right.circle.fill")
                                    }
                                    .opacity(isLoading ? 0 : 1)

                                    if isLoading {
                                        ProgressView()
                                            .progressViewStyle(.circular)
                                            .tint(Color.apexOnAccent)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.apexMainColor)
                                // Dark text on the sky blue in both appearances.
                                .foregroundColor(Color.apexOnAccent)
                                .cornerRadius(10)
                            }
                            .buttonStyle(.apexPlain)
                            .disabled(isLoading)
                            .accessibilityIdentifier("login-button")
                            
                            Button("forgot_password") {
                                showForgotPassword = true
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.apexAccentText)
                            .disabled(isLoading)
                            .accessibilityIdentifier("forgot-password-button")
                        }
                    }
                    .padding(.horizontal, 24)
                    // The message is about what was typed before.
                    .onChange(of: username) { showError = false }
                    .onChange(of: password) { showError = false }
                    
                    Spacer(minLength: 0)
                }
                .frame(minHeight: geo.size.height)
            }
        }
        // The language can be changed before logging in too.
        .overlay(alignment: .topTrailing) {
            LanguageMenu {
                Label {
                    Text(verbatim: AppLanguage.current.uppercased())
                } icon: {
                    Image(systemName: "globe")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.apexAccentText)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.apexMainColor.opacity(0.1)))
            }
            .accessibilityLabel(Text("language"))
            .accessibilityIdentifier("login-language")
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
        .sheet(isPresented: $showForgotPassword) {
            ForgotPasswordView()
        }
        // As on the web: a coach logs in as a coach, or as a client to
        // see their own trainings. Back stays on login.
        .confirmationDialog(
            "login_choose_profile",
            isPresented: $showProfileChoice,
            titleVisibility: .visible,
            presenting: coachLogin
        ) { login in
            Button("login_profile_coach") {
                chooseProfile(LoginResponse.coachProfile, coachLogin: login)
            }
            .accessibilityIdentifier("login-profile-coach")
            Button("login_profile_client") {
                chooseProfile(LoginResponse.clientProfile, coachLogin: login)
            }
            .accessibilityIdentifier("login-profile-client")
            Button("login_choose_profile_back", role: .cancel) {
                coachLogin = nil
            }
        }
    }

    private func completeLogin(token: String) {
        coachLogin = nil
        authManager.login(token: token)
        PushTokenService.registerCurrentToken()
    }

    /// The first login already uses the coach profile; another profile
    /// logs in again with it (which ends the first session).
    private func chooseProfile(_ profile: String, coachLogin login: LoginResponse) {
        if profile == (login.profile ?? LoginResponse.coachProfile) {
            completeLogin(token: login.token)
            return
        }
        Task {
            isLoading = true
            showError = false
            defer { isLoading = false }
            do {
                let response = try await authManager.sendLoginRequest(
                    username: username,
                    password: password,
                    profile: profile
                )
                completeLogin(token: response.token)
            } catch {
                coachLogin = nil
                errorMessage = mapError(error)
                showError = true
            }
        }
    }
}

/// Sends the password reset email, same as "Forgot password?" on the web.
/// The email links to the web app where the new password is set.
struct ForgotPasswordView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var isSending = false
    @State private var isSent = false
    @State private var errorMessage: String?

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isValid: Bool {
        trimmedEmail.contains("@") && trimmedEmail.contains(".")
    }

    var body: some View {
        NavigationStack {
            Form {
                if isSent {
                    Section {
                        Label {
                            Text("forgot_password_sent")
                        } icon: {
                            Image(systemName: "envelope.badge")
                                .foregroundStyle(Color.apexAccentText)
                        }
                    }
                } else {
                    Section {
                        TextField("email", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.send)
                            .onSubmit {
                                guard isValid else { return }
                                Task { await send() }
                            }
                    } footer: {
                        if let errorMessage {
                            Text(LocalizedStringKey(errorMessage))
                                .foregroundStyle(.red)
                        } else {
                            Text("forgot_password_hint")
                        }
                    }

                    Section {
                        Button {
                            Task { await send() }
                        } label: {
                            HStack {
                                Spacer()
                                if isSending {
                                    ProgressView()
                                } else {
                                    Text("send_reset_link")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(!isValid || isSending)
                    }
                }
            }
            .navigationTitle("forgot_password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("close") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @MainActor
    private func send() async {
        isSending = true
        errorMessage = nil
        defer { isSending = false }

        struct Request: Encodable { let email: String }

        do {
            let url = AppEnvironment.apiURL.appendingPathComponent("authentication/forgot-password")
            // The API answers the same whether the email exists or not.
            try await APIClient.shared.requestData(
                url,
                method: .post,
                body: JSONEncoder().encode(Request(email: trimmedEmail))
            )
            isSent = true
        } catch {
            errorMessage = mapError(error)
        }
    }
}

#Preview {
    LoginView()
}

