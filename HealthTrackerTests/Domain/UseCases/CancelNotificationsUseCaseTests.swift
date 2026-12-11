//
//  CancelNotificationsUseCaseTests.swift
//  HealthTrackerTests
//
//  Created by Gustavo Araujo Santos on 02/28/26.
//

import Foundation
@testable import HealthTracker
import Testing

@MainActor
struct CancelNotificationsUseCaseTests {
    @Test func execute_cancelsPendingNotifications() async {
        let mockService = MockNotificationService()
        let mockLogger = MockLogger()
        let useCase = CancelNotificationsUseCase(notificationService: mockService, logger: mockLogger)
        await useCase.execute(now: TestDataBuilder.fixedNoon)

        // Verify pending notifications were cancelled (NOTIF-11)
        #expect(mockService.cancelNotificationsCalled == true)
    }

    /// Called from the main actor, the blocking system call still runs off the main thread.
    @Test func execute_runsOffMainThread() async {
        let mockService = MockNotificationService()
        let useCase = CancelNotificationsUseCase(notificationService: mockService, logger: MockLogger())
        await useCase.execute(now: TestDataBuilder.fixedNoon)

        #expect(mockService.cancelNotificationsRanOnMainThread == false)
    }

    @Test func execute_removesDeliveredNotifications() async {
        let mockService = MockNotificationService()
        let mockLogger = MockLogger()
        let useCase = CancelNotificationsUseCase(notificationService: mockService, logger: mockLogger)
        await useCase.execute(now: TestDataBuilder.fixedNoon)

        // Verify delivered notifications were removed (NOTIF-14)
        #expect(mockService.removeDeliveredNotificationsCalled == true)
    }

    /// Noon UTC on 2024-02-20 is already 2024-02-21 in Auckland (UTC+13) and still 2024-02-20 in Honolulu (UTC-10).
    @Test(arguments: [
        ("Pacific/Auckland", "2024-02-21"),
        ("Pacific/Honolulu", "2024-02-20")
    ])
    func execute_cancelsTheDayOfNowInTheCalendarsTimeZone(timeZone: String, day: String) async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: timeZone))
        let mockService = MockNotificationService()
        let useCase = CancelNotificationsUseCase(
            notificationService: mockService,
            logger: MockLogger(),
            calendar: calendar
        )
        await useCase.execute(now: TestDataBuilder.fixedNoon)

        let expectedIdentifiers = ["lunch-reminder-\(day)", "evening-reminder-\(day)"]

        // Verify both cancel and remove operations use that day's identifiers (NOTIF-13)
        #expect(mockService.cancelNotificationsIdentifiers == [expectedIdentifiers])
        #expect(mockService.removeDeliveredNotificationsIdentifiers == [expectedIdentifiers])
    }

    @Test func execute_cancelsOnlyTwoNotifications() async {
        let mockService = MockNotificationService()
        let mockLogger = MockLogger()
        let useCase = CancelNotificationsUseCase(notificationService: mockService, logger: mockLogger)
        await useCase.execute(now: TestDataBuilder.fixedNoon)

        // Verify exactly 2 identifiers in first cancellation call
        #expect(mockService.cancelNotificationsIdentifiers.first?.count == 2)
        #expect(mockService.removeDeliveredNotificationsIdentifiers.first?.count == 2)
    }

    // MARK: - Edge Cases

    @Test func execute_handlesMultipleCancellationCalls() async {
        let mockService = MockNotificationService()
        let mockLogger = MockLogger()
        let useCase = CancelNotificationsUseCase(notificationService: mockService, logger: mockLogger)

        // Execute twice to simulate rapid data entry
        await useCase.execute(now: TestDataBuilder.fixedNoon)
        await useCase.execute(now: TestDataBuilder.fixedNoon)

        // Each call is recorded
        #expect(mockService.cancelNotificationsCalled == true)
        #expect(mockService.cancelNotificationsIdentifiers.count == 2) // Two separate calls tracked
        #expect(mockService.removeDeliveredNotificationsIdentifiers.count == 2)
    }

    /// Every save fires its own `execute()`, and they now run in parallel off the main actor.
    @Test func execute_concurrentCalls_recordsEveryCall() async {
        let mockService = MockNotificationService()
        let mockLogger = MockLogger()
        let useCase = CancelNotificationsUseCase(notificationService: mockService, logger: mockLogger)

        await withTaskGroup { group in
            for _ in 0 ..< 1000 {
                group.addTask { await useCase.execute(now: TestDataBuilder.fixedNoon) }
            }
        }

        #expect(mockService.cancelNotificationsIdentifiers.count == 1000)
        #expect(mockService.removeDeliveredNotificationsIdentifiers.count == 1000)
        #expect(mockLogger.infoMessages.count == 1000)
    }
}
