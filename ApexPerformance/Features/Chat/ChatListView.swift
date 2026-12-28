//
//  ChatListView.swift
//  ApexPerformance
//

import SwiftUI

/// Chat, opened from the floating button: conversations between a coach
/// and their clients, newest activity first. Either side can start a chat;
/// only the coach can turn it off, then it stays read only for both.
struct ChatListView: View {
    // Shown as a sheet over the tabs.
    var showsCloseButton = false

    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var toastManager: ToastManager
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = ChatStore.shared
    @ObservedObject private var notificationRouter = NotificationRouter.shared

    @State private var path: [UUID] = []
    @State private var showContactPicker = false
    @State private var pickedContact: ChatContact?
    @State private var isStarting = false

    private var isCoach: Bool {
        authManager.hasRole(role: "Coach")
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    ApexScreenHeader(title: "chat_title", subtitle: "chat_encrypted_info")
                        .padding(.horizontal, 20)
                        .padding(.top, 8)

                    Button("chat_new") {
                        pickedContact = nil
                        showContactPicker = true
                    }
                    .buttonStyle(ApexPrimaryButtonStyle(systemImage: "plus"))
                    .disabled(isStarting)
                    .padding(.horizontal, 20)

                    CardView {
                        if store.conversations.isEmpty {
                            if store.hasLoaded {
                                Text(isCoach ? LocalizedStringKey("chat_empty_coach") : LocalizedStringKey("chat_empty_client"))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 8)
                            } else {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                        } else {
                            LazyVStack(spacing: 0) {
                                ShowMoreForEach(items: store.conversations) { conversation in
                                    NavigationLink(value: conversation.id) {
                                        row(conversation)
                                    }
                                    .buttonStyle(.apexPlain)
                                    .accessibilityIdentifier("chat-row")

                                    if conversation.id != store.conversations.last?.id {
                                        Divider().padding(.leading, 60)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 24)
            }
            .background(Color.apexBackground)
            .refreshable {
                await Task { await store.refresh() }.value
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                ChatConversationView(conversationId: id)
            }
            .toolbar {
                if showsCloseButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(Color.apexAccentText)
                        }
                        .accessibilityIdentifier("chat-close")
                        .accessibilityLabel(Text("close"))
                    }
                }
            }
            .sheet(isPresented: $showContactPicker, onDismiss: {
                if let contact = pickedContact {
                    Task { await startChat(with: contact) }
                }
            }) {
                ChatContactPickerView(title: isCoach ? "chat_choose_client" : "chat_choose_coach") { contact in
                    pickedContact = contact
                    showContactPicker = false
                }
            }
            .onAppear { openPendingConversation() }
            .onChange(of: notificationRouter.pendingConversationId) { openPendingConversation() }
        }
    }

    private func row(_ conversation: ChatConversation) -> some View {
        let other = conversation.otherParticipant(for: store.userId)
        return HStack(spacing: 12) {
            UserAvatarView(name: other.fullName, pictureUrl: other.pictureUrl)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(verbatim: other.fullName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if !conversation.isEnabled {
                        Image(systemName: "pause.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("chat_disabled"))
                    }
                    Spacer()
                    if let date = conversation.lastMessageAt {
                        Text(verbatim: Self.shortDate(date))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    lastMessageText(conversation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if conversation.unreadCount > 0 {
                        Text(verbatim: conversation.unreadCount > 99 ? "99+" : "\(conversation.unreadCount)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.apexOnAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.apexAccent))
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func lastMessageText(_ conversation: ChatConversation) -> Text {
        guard let message = conversation.lastMessage else { return Text("chat_no_messages") }
        let content: Text
        if message.isImage {
            content = Text(message.attachment?.isGIF == true ? "chat_gif" : "chat_photo")
        } else if message.isWorkout {
            content = Text("chat_shared_workout") + Text(verbatim: message.workout.map { ": \($0.name.localized)" } ?? "")
        } else {
            content = message.content.map { Text(verbatim: $0) } ?? Text("chat_unreadable")
        }
        return message.senderUserId == store.userId ? Text("chat_you") + Text(verbatim: ": ") + content : content
    }

    // Time today, date otherwise.
    static func shortDate(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : DateFormatter.dateWithDots.string(from: date)
    }

    private func openPendingConversation() {
        guard let id = notificationRouter.pendingConversationId else { return }
        notificationRouter.pendingConversationId = nil
        path = [id]
    }

    /// Opens the chat with the contact, starting it when there is none yet.
    /// An existing chat opens as it is, also when the coach turned it off.
    @MainActor
    private func startChat(with contact: ChatContact) async {
        if let id = contact.conversationId {
            path = [id]
            return
        }

        isStarting = true
        defer { isStarting = false }

        do {
            let conversation: ChatConversation
            if isCoach {
                conversation = try await ChatAPI.setConversation(clientId: contact.id, isEnabled: true)
            } else {
                conversation = try await ChatAPI.start(coachId: contact.id)
            }
            store.upsert(conversation)
            path = [conversation.id]
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }
}

/// People the user can chat with (clients for a coach, coaches for a
/// client); tapping one picks them.
struct ChatContactPickerView: View {
    let title: LocalizedStringKey
    let onPick: (ChatContact) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var toastManager: ToastManager

    @State private var contacts: [ChatContact] = []
    @State private var searchText = ""
    @State private var isLoading = false

    private var filteredContacts: [ChatContact] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return contacts }
        return contacts.filter { $0.fullName.localizedStandardContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if contacts.isEmpty, !isLoading {
                    Text("chat_no_contacts")
                        .foregroundStyle(.secondary)
                }
                ShowMoreForEach(items: filteredContacts) { contact in
                    Button {
                        onPick(contact)
                    } label: {
                        HStack(spacing: 12) {
                            UserAvatarView(name: contact.fullName, pictureUrl: contact.pictureUrl, size: 34)
                            Text(verbatim: contact.fullName)
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if contact.conversationId != nil {
                                Image(systemName: contact.isEnabled ? "bubble.left.and.bubble.right" : "pause.circle")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
            .searchable(text: $searchText, prompt: Text("search"))
            .overlay {
                if isLoading && contacts.isEmpty {
                    ProgressView()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(Color.apexAccentText)
                    }
                    .accessibilityLabel(Text("cancel"))
                }
            }
            .task {
                await load()
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            contacts = try await ChatAPI.contacts()
        } catch let error where error.isCancellation {
            return
        } catch {
            toastManager.show(LocalizedStringKey(mapError(error)), type: .error)
        }
    }
}

/// Opens the chat sheet over the tabs. Set by HomeView for users who
/// can chat (coaches and clients); nil for everyone else.
struct OpenChatAction {
    let action: () -> Void

    func callAsFunction() {
        action()
    }
}

private struct OpenChatKey: EnvironmentKey {
    static let defaultValue: OpenChatAction? = nil
}

extension EnvironmentValues {
    var openChat: OpenChatAction? {
        get { self[OpenChatKey.self] }
        set { self[OpenChatKey.self] = newValue }
    }
}

/// Whether the top bars show the notification bell: set by HomeView for
/// the tabs of users who have it (clients, staff with appointments).
private struct ShowsNotificationBellKey: EnvironmentKey {
    static let defaultValue = false
}

/// Told by a tab's first screen when it appears and disappears (also when a
/// screen is pushed over it), so HomeView knows whether a tab shows a pushed
/// screen when the user taps it in the tab bar.
struct TabRootVisibilityAction {
    let action: (Bool) -> Void

    func callAsFunction(_ isVisible: Bool) {
        action(isVisible)
    }
}

private struct TabRootVisibilityKey: EnvironmentKey {
    static let defaultValue: TabRootVisibilityAction? = nil
}

extension EnvironmentValues {
    var showsNotificationBell: Bool {
        get { self[ShowsNotificationBellKey.self] }
        set { self[ShowsNotificationBellKey.self] = newValue }
    }

    var tabRootVisibility: TabRootVisibilityAction? {
        get { self[TabRootVisibilityKey.self] }
        set { self[TabRootVisibilityKey.self] = newValue }
    }
}

extension View {
    /// Round chat button with the unread count on the leading side of the
    /// top bar and the notification bell on the trailing side, on every
    /// screen of the tabs: their first screens (`isTabRoot`) and the screens
    /// pushed from them. Nothing for users who can't chat or have no bell,
    /// nor in sheets (chat, forms), where HomeView's values don't reach.
    func topBarActions(isTabRoot: Bool = false) -> some View {
        modifier(TopBarActionsModifier(isTabRoot: isTabRoot))
    }
}

private struct TopBarActionsModifier: ViewModifier {
    let isTabRoot: Bool

    @Environment(\.openChat) private var openChat
    @Environment(\.showsNotificationBell) private var showsNotificationBell
    @Environment(\.tabRootVisibility) private var tabRootVisibility

    func body(content: Content) -> some View {
        content
            .toolbar {
                if let openChat {
                    ChatToolbarItem(action: openChat.action)
                }
                if showsNotificationBell {
                    ToolbarItem(placement: .topBarTrailing) {
                        NotificationBellButton()
                    }
                }
            }
            .onAppear {
                if isTabRoot { tabRootVisibility?.action(true) }
            }
            .onDisappear {
                if isTabRoot { tabRootVisibility?.action(false) }
            }
    }
}

/// The chat button in the top bar, on the same background as the bell and
/// the other top bar buttons.
private struct ChatToolbarItem: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            ChatToolbarButton(action: action)
        }
    }
}

/// Chat button in the top bar, drawn like the notification bell: the blue
/// outlined icon with the unread count in a red badge at its top right.
struct ChatToolbarButton: View {
    let action: () -> Void

    @ObservedObject private var chatStore = ChatStore.shared

    var body: some View {
        let unreadCount = chatStore.unreadCount
        Button(action: action) {
            Image(systemName: "bubble.left.and.bubble.right")
                .foregroundStyle(Color.apexAccentText)
                .overlay(alignment: .topTrailing) {
                    if unreadCount > 0 {
                        Text(verbatim: unreadCount > 99 ? "99+" : "\(unreadCount)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Capsule().fill(Color.red))
                            .offset(x: 10, y: -8)
                    }
                }
        }
        .accessibilityIdentifier("chat-button")
        .accessibilityLabel(Text("tab_chat"))
        .accessibilityValue(unreadCount > 0 ? Text(verbatim: "\(unreadCount)") : Text(verbatim: ""))
    }
}
