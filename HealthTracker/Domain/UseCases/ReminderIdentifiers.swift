//
//  ReminderIdentifiers.swift
//  HealthTracker
//

import Foundation

/// The identifiers of one day's lunch and evening reminders ("lunch-reminder-2026-02-28").
/// `ScheduleNotificationsUseCase` schedules under them and `CancelNotificationsUseCase` cancels by them,
/// so both build them here: a mismatch would leave today's reminders firing after a log.
nonisolated struct ReminderIdentifiers {
    let lunch: String
    let evening: String

    /// - Parameters:
    ///   - date: Any moment in the day.
    ///   - calendar: The calendar whose time zone decides which day `date` falls in. The date itself is
    ///     always the Gregorian ISO day in ASCII digits, whatever the device's calendar and locale.
    init(forDayOf date: Date, in calendar: Calendar = .current) {
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
        lunch = "lunch-reminder-\(day)"
        evening = "evening-reminder-\(day)"
    }
}
