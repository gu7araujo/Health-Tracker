//
//  NotificationPermissionManager.swift
//  HealthTracker
//
//  Created by Gustavo Araujo Santos on 02/28/26.
//

import Foundation

/// Actor responsible for the launch-time notification setup.
///
/// On the first launch it requests notification permission, once (following iOS best practices),
/// tracked by a flag store (`UserDefaults` in production). On every launch with permission
/// it tops the reminder window up to 30 days ahead. Dependencies are injected so every branch
/// can be unit-tested with fakes.
///
/// The actor gracefully handles permission denial and errors without crashing the app
/// (NOTIF-03 requirement).
actor NotificationPermissionManager {
    // MARK: - Constants

    /// Flag key for tracking if notification permission has been requested
    static let hasRequestedKey = "hasRequestedNotificationPermission"

    // MARK: - Public Methods

    /// Requests notification permission on first launch, and keeps 30 days of reminders scheduled.
    ///
    /// On the first launch it runs RequestNotificationPermissionUseCase against the notification
    /// service. The result (granted or denied) is logged but the app continues normally in either
    /// case, and the flag is set so the request never repeats.
    ///
    /// Whenever permission is granted (just now, or earlier, including later in Settings), it
    /// schedules the lunch and evening reminders for the 30 days from `now` with
    /// ScheduleNotificationsUseCase. Once today is logged, today's are cancelled again with
    /// CancelNotificationsUseCase, so a reminder the user dismissed by logging doesn't come back.
    ///
    /// Permission denial or errors are handled gracefully - they are logged but do NOT
    /// crash the app. This satisfies NOTIF-03 (graceful degradation requirement).
    ///
    /// - Parameters:
    ///   - flags: Where the "already requested" flag lives. Defaults to `UserDefaults.standard`.
    ///   - notificationService: The service that requests permission and schedules notifications.
    ///   - repository: Where today's log is looked up.
    ///   - now: The launch moment the reminder window starts from.
    ///   - logger: Logger for the permission flow.
    @MainActor
    static func setUpOnLaunch(
        flags: MigrationFlagStore = UserDefaults.standard,
        notificationService: NotificationServiceProtocol = NotificationService(),
        repository: HealthDataRepositoryProtocol = HealthDataRepository(),
        now: Date = Date(),
        logger: LoggerProtocol = LoggerFactory.domainLogger(category: "Notifications")
    ) async {
        // First launch - request notification permission
        if !flags.isDone(hasRequestedKey) {
            let useCase = RequestNotificationPermissionUseCase(
                notificationService: notificationService,
                logger: logger
            )
            do {
                let granted = try await useCase.execute()
                logger.info("Notification permission: \(granted ? "granted" : "denied")")
            } catch {
                // Log error but DON'T crash - graceful degradation per NOTIF-03
                logger.error("Failed to request notification permission: \(error.localizedDescription)")
            }
            // Mark as requested regardless of result (granted, denied, or error)
            // This prevents repeated permission dialogs on subsequent launches
            flags.markDone(hasRequestedKey)
        }

        guard await notificationService.authorizationStatus() == .authorized else { return }

        do {
            try await ScheduleNotificationsUseCase(notificationService: notificationService, logger: logger)
                .execute(now: now)
        } catch {
            // Log error but DON'T crash - graceful degradation per NOTIF-03
            logger.error("Failed to schedule notifications: \(error.localizedDescription)")
        }

        // Checked after scheduling, even a failed one, so a day logged while the window was scheduled is caught too
        if repository.dayData(for: now) != nil {
            do {
                try await CancelNotificationsUseCase(notificationService: notificationService, logger: logger)
                    .execute(now: now)
            } catch {
                logger.error("Failed to cancel today's notifications: \(error.localizedDescription)")
            }
        }
    }
}
