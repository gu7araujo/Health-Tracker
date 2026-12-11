//
//  CancelNotificationsUseCase.swift
//  HealthTracker
//
//  Created by Gustavo Araujo Santos on 02/28/26.
//

import Foundation

/// Use case for canceling daily notification reminders when user logs health data.
///
/// This use case implements smart cancellation logic to prevent notification fatigue.
/// When the user logs any health data (meal, workout, water, mood), all notifications
/// for today are canceled to avoid nagging the user after they've already engaged.
///
/// The implementation cancels both pending notifications (not yet fired) and delivered
/// notifications (visible in Notification Center). It targets only today's date-specific
/// identifiers, preserving future days' notifications.
///
/// The service queues the removals and returns at once; they reach `usernotificationsd`
/// later, which can take minutes while it is busy (for example on a freshly booted device).
///
/// Satisfies requirements NOTIF-11, NOTIF-12, NOTIF-13, NOTIF-14.
final nonisolated class CancelNotificationsUseCase: Sendable {
    private let notificationService: NotificationServiceProtocol
    private let logger: LoggerProtocol
    private let calendar: Calendar

    /// - Parameter calendar: The calendar whose time zone decides which day's reminders are cancelled.
    ///   The default follows the device's time zone as it changes, since the use case outlives a trip.
    init(
        notificationService: NotificationServiceProtocol,
        logger: LoggerProtocol,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.notificationService = notificationService
        self.logger = logger
        self.calendar = calendar
    }

    /// Cancels all notifications for today (both pending and delivered).
    ///
    /// Cancels both pending and delivered notifications under the day's
    /// `ReminderIdentifiers` ("lunch-reminder-2026-02-28", "evening-reminder-2026-02-28").
    ///
    /// The operation persists automatically through iOS notification system, so it
    /// survives force-quit without additional state management (satisfies NOTIF-14).
    ///
    /// The init's `calendar` decides which day `now` falls in (satisfies NOTIF-13).
    ///
    /// - Parameter now: A moment in the day whose reminders are cancelled.
    @concurrent func execute(now: Date = Date()) async {
        // Today's identifiers (NOTIF-13)
        let reminders = ReminderIdentifiers(forDayOf: now, in: calendar)
        let identifiers = [reminders.lunch, reminders.evening]

        logger.debug("Canceling notifications: \(identifiers)")

        // Cancel pending notifications (not yet delivered)
        notificationService.cancelNotifications(withIdentifiers: identifiers)

        // Remove delivered notifications (visible in Notification Center)
        notificationService.removeDeliveredNotifications(withIdentifiers: identifiers)

        logger.info("Queued cancellation of notifications: \(identifiers)")
    }
}
