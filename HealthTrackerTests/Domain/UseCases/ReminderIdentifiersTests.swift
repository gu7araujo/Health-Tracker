//
//  ReminderIdentifiersTests.swift
//  HealthTrackerTests
//

import Foundation
@testable import HealthTracker
import Testing

@MainActor
struct ReminderIdentifiersTests {
    /// Scheduling and cancelling must agree on the date whatever calendar the device uses,
    /// so the date is always the Gregorian ISO day.
    @Test(arguments: [Calendar.Identifier.gregorian, .buddhist, .japanese, .islamicUmmAlQura, .hebrew])
    func init_usesTheGregorianISODay_inAnyCalendar(_ identifier: Calendar.Identifier) throws {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))

        let reminders = ReminderIdentifiers(forDayOf: TestDataBuilder.fixedNoon, in: calendar)

        #expect(reminders.lunch == "lunch-reminder-2024-02-20")
        #expect(reminders.evening == "evening-reminder-2024-02-20")
    }

    /// Midnight UTC on Feb 20 is still Feb 19 in São Paulo (UTC-3).
    @Test func init_usesTheCalendarsTimeZoneDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))

        let reminders = ReminderIdentifiers(forDayOf: TestDataBuilder.fixedDate, in: calendar)

        #expect(reminders.lunch == "lunch-reminder-2024-02-19")
    }
}
