//
//  DayDataContainerTests.swift
//  HealthTrackerTests
//
//  Tests for DayDataContainer model covering Codable conformance.
//

import Foundation
@testable import HealthTracker
import Testing

@MainActor
struct DayDataContainerTests {
    // MARK: - Initialization Tests

    @Test func initialization_withEmptyArray() {
        let container = DayDataContainer(days: [])

        #expect(container.days.isEmpty)
    }

    @Test func initialization_withDays() {
        let day1 = TestDataBuilder.makeOptimalDay()
        let day2 = TestDataBuilder.makeModerateDay()
        let container = DayDataContainer(days: [day1, day2])

        #expect(container.days.count == 2)
        #expect(container.days[0] == day1)
        #expect(container.days[1] == day2)
    }

    // MARK: - Shipped Files

    /// Files users already have on disk and in iCloud. Never edit these strings: a change that breaks one
    /// needs decode-time healing in the entity or a migration in `DataMigration.swift`.
    @Test(arguments: [
        // Current shape
        """
        {"days":[{"date":700000000,"water":1.5,"mood":"Good",
        "meals":[{"id":"11111111-1111-1111-1111-111111111111","items":["Rice"],"quantity":1,"satisfaction":2}],
        "workouts":[{"id":"22222222-2222-2222-2222-222222222222","description":"Run",
        "duration":{"minutes":30},"intensity":1}]}]}
        """,
        // First release: single meal description, enum duration, no intensity
        """
        {"days":[{"date":700000000,"water":1.5,"mood":"Good",
        "meals":[{"id":"11111111-1111-1111-1111-111111111111","description":"Rice","quantity":1,"satisfaction":2}],
        "workouts":[{"id":"22222222-2222-2222-2222-222222222222","description":"Run","duration":1}]}]}
        """
    ])
    func decode_shippedFile_keepsEveryValue(json: String) throws {
        let day = try #require(try JSONDecoder().decode(DayDataContainer.self, from: Data(json.utf8)).days.first)

        #expect(day.date == Date(timeIntervalSinceReferenceDate: 700_000_000))
        #expect(day.water == 1.5)
        #expect(day.mood == .good)
        #expect(day.meals.map(\.items) == [["Rice"]])
        #expect(day.meals.map(\.quantity) == [.small])
        #expect(day.meals.map(\.satisfaction) == [.eighty])
        #expect(day.workouts.map(\.description) == ["Run"])
        #expect(day.workouts.map(\.duration.minutes) == [30])
        #expect(day.workouts.map(\.intensity) == [.medium])
    }

    // MARK: - Codable Tests

    @Test func codable_roundTrip_withEmptyArray() throws {
        let original = DayDataContainer(days: [])

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DayDataContainer.self, from: encoded)

        #expect(decoded.days.isEmpty)
    }

    @Test func codable_roundTrip_withSingleDay() throws {
        let day = TestDataBuilder.makeOptimalDay()
        let original = DayDataContainer(days: [day])

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DayDataContainer.self, from: encoded)

        #expect(decoded.days.count == 1)
        #expect(decoded.days[0] == day)
    }

    @Test func codable_roundTrip_withMultipleDays() throws {
        let day1 = TestDataBuilder.makeOptimalDay(date: TestDataBuilder.fixedDate)
        let day2 = TestDataBuilder.makeModerateDay(date: TestDataBuilder.fixedDatePlusOne)
        let day3 = TestDataBuilder.makePoorDay(date: TestDataBuilder.fixedDate)
        let original = DayDataContainer(days: [day1, day2, day3])

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DayDataContainer.self, from: encoded)

        #expect(decoded.days.count == 3)
        #expect(decoded.days[0] == day1)
        #expect(decoded.days[1] == day2)
        #expect(decoded.days[2] == day3)
    }

    @Test func codable_preservesAllDayDataProperties() throws {
        let day = TestDataBuilder.makeOptimalDay()
        let original = DayDataContainer(days: [day])

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DayDataContainer.self, from: encoded)

        let decodedDay = decoded.days[0]
        #expect(decodedDay.date == day.date)
        #expect(decodedDay.meals.count == day.meals.count)
        #expect(decodedDay.workouts.count == day.workouts.count)
        #expect(decodedDay.water == day.water)
        #expect(decodedDay.mood == day.mood)
    }

    @Test func codable_handlesEmptyDays() throws {
        let emptyDay = TestDataBuilder.makeEmptyDay()
        let original = DayDataContainer(days: [emptyDay])

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DayDataContainer.self, from: encoded)

        #expect(decoded.days.count == 1)
        #expect(decoded.days[0].meals.isEmpty)
        #expect(decoded.days[0].workouts.isEmpty)
        #expect(decoded.days[0].water == nil)
        #expect(decoded.days[0].mood == nil)
    }
}
