//
//  AppDelegate.swift
//  ApexPerformance
//
//  Created for Firebase Cloud Messaging integration
//

import UIKit
import FirebaseCore
import FirebaseCrashlytics
import FirebaseMessaging
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        
        // Configure Firebase
        FirebaseApp.configure()
        // Crash reports (Crashlytics) only from TestFlight and App Store builds.
        #if DEBUG
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(false)
        #endif
        
        // Set up notifications
        UNUserNotificationCenter.current().delegate = self
        Self.registerNotificationCategories()
        
        let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
        UNUserNotificationCenter.current().requestAuthorization(
            options: authOptions,
            completionHandler: { granted, error in
                #if DEBUG
                if granted {
                    print("✅ Notification permission granted")
                } else {
                    print("❌ Notification permission denied")
                }
                #endif
            }
        )
        
        application.registerForRemoteNotifications()
        
        // Set FCM messaging delegate
        Messaging.messaging().delegate = self

        // Live Activities of trainings started by push (client, coach's other iPhones).
        if application.isProtectedDataAvailable {
            KeychainService.shared.makeAvailableInBackground()
        }
        MainActor.assumeIsolated { LiveActivityPushService.shared.start() }
        
        return true
    }
    
    // MARK: - FCM Token
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        if let token = fcmToken {
            PushTokenService.register(token)
        }
    }
    
    // MARK: - APNs Token
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        #if DEBUG
        print("❌ Failed to register for remote notifications: \(error.localizedDescription)")
        #endif
    }

    // MARK: - Handle Notifications

    // Called when notification arrives while app is in foreground
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // A message of the chat that is open on screen isn't shown again.
        let userInfo = notification.request.content.userInfo
        if userInfo["type"] as? String == "chat_message",
           let id = (userInfo["conversationId"] as? String).flatMap(UUID.init(uuidString:)),
           MainActor.assumeIsolated({ ChatStore.shared.openConversationId == id }) {
            completionHandler([])
            return
        }

        // The bell shows the new notification too.
        Task { @MainActor in await NotificationInbox.shared.refreshCount() }

        // Show notification even when app is in foreground
        completionHandler([[.banner, .sound, .badge]])
    }

    // MARK: - Training end reminder

    // Category of the backend's reminder that a training started an hour ago is
    // still running (aps.category), with "End training", which ends it without
    // opening the app.
    static let trainingEndReminderCategory = "TRAINING_END_REMINDER"
    static let endTrainingAction = "END_TRAINING"

    // A session's reminder ends all its trainings: the API sends a category with the session's size
    // (TRAINING_END_REMINDER_SESSION_3 or _MANY, from iOS 1.27), whose action says "End session (3)".
    static let maxCountedSession = 12
    // After an end from a reminder or the Live Activity: a notification with Undo.
    static let trainingEndedCategory = "TRAINING_ENDED"
    static let undoEndAction = "UNDO_END_TRAINING"
    // How long that Undo works.
    static let undoMinutes = 5.0

    private static func registerNotificationCategories() {
        func category(_ identifier: String, _ title: String) -> UNNotificationCategory {
            let action = UNNotificationAction(identifier: endTrainingAction, title: title,
                                              options: [.authenticationRequired])
            return UNNotificationCategory(identifier: identifier, actions: [action], intentIdentifiers: [],
                                          options: [])
        }
        var categories: Set<UNNotificationCategory> = [category(trainingEndReminderCategory, String(localized: "end_training"))]
        for clients in 2...maxCountedSession {
            categories.insert(category("\(trainingEndReminderCategory)_SESSION_\(clients)",
                                       String(localized: "end_session_count \(clients)")))
        }
        categories.insert(category("\(trainingEndReminderCategory)_SESSION_MANY", String(localized: "end_session")))
        let undo = UNNotificationAction(identifier: undoEndAction, title: String(localized: "undo"),
                                        options: [.authenticationRequired])
        categories.insert(UNNotificationCategory(identifier: trainingEndedCategory, actions: [undo],
                                                 intentIdentifiers: [], options: []))
        UNUserNotificationCenter.current().setNotificationCategories(categories)
    }

    /// "Ended at 10:12" with Undo after a training (and its session) was ended without opening the
    /// app: from the reminder or the Live Activity.
    @MainActor
    static func showEnded(id: UUID, startedAt: Date, otherIds: [UUID]) async {
        let content = UNMutableNotificationContent()
        let time = Date.now.formatted(date: .omitted, time: .shortened)
        let count = otherIds.count + 1
        content.title = count > 1 ? String(localized: "session_ended_at \(time) \(count)")
            : String(localized: "training_ended_at \(time)")
        content.body = String(localized: "undo_end_hint")
        content.categoryIdentifier = trainingEndedCategory
        content.userInfo = [
            "trainingId": id.uuidString,
            "startedAt": ISO8601DateFormatter().string(from: startedAt),
            "trainingIds": ([id] + otherIds).map(\.uuidString).joined(separator: ","),
            "endedAt": Date.now.timeIntervalSince1970
        ]
        let request = UNNotificationRequest(identifier: "ended-\(id.uuidString)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// Undo of an end from a reminder or the Live Activity: the trainings run again from their start
    /// and aren't completed, within a few minutes of the end.
    @MainActor
    private static func undoEnd(from notification: UNNotification) async {
        let userInfo = notification.request.content.userInfo
        guard let startedAt = (userInfo["startedAt"] as? String).flatMap(date(fromISO8601:)),
              let endedAt = userInfo["endedAt"] as? Double,
              Date.now.timeIntervalSince1970 - endedAt <= undoMinutes * 60 else { return }
        let ids = ((userInfo["trainingIds"] as? String) ?? "")
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0).trimmingCharacters(in: .whitespaces)) }
        await Training.undoEnd(ids: ids, startedAt: startedAt)
    }

    /// Ends the training of the reminder (PUT trainings/{id}/times with its
    /// start and the end now) and its Live Activity on this iPhone. If that
    /// fails, the reminder is shown again so the coach can retry or open it.
    @MainActor
    private static func endTraining(from notification: UNNotification) async {
        let userInfo = notification.request.content.userInfo
        guard let id = (userInfo["trainingId"] as? String).flatMap(UUID.init(uuidString:)),
              let startedAt = (userInfo["startedAt"] as? String).flatMap(date(fromISO8601:)) else { return }

        // A session's reminder: all its trainings ("id,id"), ended together.
        let otherIds = ((userInfo["trainingIds"] as? String) ?? "")
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0).trimmingCharacters(in: .whitespaces)) }
            .filter { $0 != id }

        do {
            try await Training.endFromReminder(id: id, startedAt: startedAt, otherIds: otherIds)
            await showEnded(id: id, startedAt: startedAt, otherIds: otherIds)
        } catch {
            #if DEBUG
            print("❌ Training \(id) could not be ended from the reminder: \(error)")
            #endif
            let request = UNNotificationRequest(identifier: UUID().uuidString,
                                                content: notification.request.content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    // "2026-11-11T10:00:00.250Z", also without the milliseconds.
    private static func date(fromISO8601 string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }

    // Called when user taps on notification
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        // "End training" of the reminder: the app stays in the background
        // until the training was ended.
        if response.actionIdentifier == Self.endTrainingAction {
            let notification = response.notification
            Task { @MainActor in
                await Self.endTraining(from: notification)
                completionHandler()
            }
            return
        }
        if response.actionIdentifier == Self.undoEndAction {
            let notification = response.notification
            Task { @MainActor in
                await Self.undoEnd(from: notification)
                completionHandler()
            }
            return
        }

        let userInfo = response.notification.request.content.userInfo
        if let type = userInfo["type"] as? String {
            let conversationId = userInfo["conversationId"] as? String
            let trainingId = userInfo["trainingId"] as? String
            let appointmentId = userInfo["appointmentId"] as? String
            Task { @MainActor in
                NotificationRouter.shared.handle(notificationType: type, conversationId: conversationId,
                                                 trainingId: trainingId, appointmentId: appointmentId)
            }
        }

        completionHandler()
    }
}
