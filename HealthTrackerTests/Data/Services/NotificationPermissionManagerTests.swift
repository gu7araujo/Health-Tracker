//
//  NotificationPermissionManagerTests.swift
//  HealthTrackerTests
//
//  Tests for NotificationPermissionManager: the first-launch permission flow and the reminder
//  top-up on later launches, driven through the injected flag store, notification service,
//  repository and logger fakes.
//

import Foundation
@testable import HealthTracker
import Testing

@MainActor
struct NotificationPermissionManagerTests {
    private enum TestError: Error {
        case boom
    }

    private let key = NotificationPermissionManager.hasRequestedKey

    /// 2024-02-20.
    private static let firstLaunch = TestDataBuilder.fixedNoon

    /// 2024-03-22, 31 days after the first launch.
    private static let laterLaunch = firstLaunch.addingTimeInterval(31 * 24 * 60 * 60)

    private func run(
        flags: MockMigrationFlagStore,
        service: MockNotificationService,
        repository: MockHealthDataRepository = MockHealthDataRepository(),
        now: Date = firstLaunch
    ) async {
        await NotificationPermissionManager.setUpOnLaunch(
            flags: flags,
            notificationService: service,
            repository: repository,
            now: now,
            logger: MockLogger()
        )
    }

    @Test("A launch 31 days after the first schedule tops reminders up to the next 30 days")
    func setUpOnLaunch_laterLaunch_extendsReminderWindow() async {
        let flags = MockMigrationFlagStore()
        let service = MockNotificationService()
        service.authorizationStatusResult = .authorized
        await run(flags: flags, service: service)

        await run(flags: flags, service: service, now: Self.laterLaunch)

        let pending = service.pendingIdentifiers
        #expect(pending.count == 60)
        #expect(pending.contains("lunch-reminder-2024-03-22"))
        #expect(pending.contains("evening-reminder-2024-04-20"))
        #expect(!pending.contains("evening-reminder-2024-03-21"))
    }

    @Test("A later launch leaves today's reminders out once today is logged")
    func setUpOnLaunch_laterLaunchWithTodayLogged_skipsTodaysReminders() async throws {
        let service = MockNotificationService()
        service.authorizationStatusResult = .authorized
        let repository = MockHealthDataRepository()
        repository.dayDataForDateResult[Self.laterLaunch] = try #require(
            TestDataBuilder.makeRecordedOptimalDay(date: Self.laterLaunch)
        )

        await run(
            flags: MockMigrationFlagStore(done: [key]),
            service: service,
            repository: repository,
            now: Self.laterLaunch
        )

        let pending = service.pendingIdentifiers
        #expect(pending.count == 58)
        #expect(!pending.contains("lunch-reminder-2024-03-22"))
        #expect(!pending.contains("evening-reminder-2024-03-22"))
        #expect(pending.contains("lunch-reminder-2024-03-23"))
    }

    @Test("Today's reminders stay out when the user logs today while the window is being scheduled")
    func setUpOnLaunch_todayLoggedDuringScheduling_cancelsTodaysReminders() async {
        let service = MockNotificationService()
        service.authorizationStatusResult = .authorized
        let repository = MockHealthDataRepository()
        let launch = Self.laterLaunch
        service.onScheduleNotification = { @MainActor in
            repository.dayDataForDateResult[launch] = TestDataBuilder.makeRecordedOptimalDay(date: launch)
        }

        await run(flags: MockMigrationFlagStore(done: [key]), service: service, repository: repository, now: launch)

        #expect(!service.pendingIdentifiers.contains("lunch-reminder-2024-03-22"))
        #expect(!service.pendingIdentifiers.contains("evening-reminder-2024-03-22"))
    }

    @Test("Today's reminders stay out when today is logged and scheduling fails partway")
    func setUpOnLaunch_todayLoggedSchedulingThrows_cancelsTodaysReminders() async throws {
        let service = MockNotificationService()
        service.authorizationStatusResult = .authorized
        service.scheduleNotificationError = TestError.boom
        let repository = MockHealthDataRepository()
        repository.dayDataForDateResult[Self.laterLaunch] = try #require(
            TestDataBuilder.makeRecordedOptimalDay(date: Self.laterLaunch)
        )

        await run(
            flags: MockMigrationFlagStore(done: [key]),
            service: service,
            repository: repository,
            now: Self.laterLaunch
        )

        #expect(service.scheduleNotificationIdentifiers == ["lunch-reminder-2024-03-22"])
        #expect(service.pendingIdentifiers.isEmpty)
    }

    @Test("A later launch without permission doesn't read the store")
    func setUpOnLaunch_notAuthorized_doesNotReadRepository() async {
        let repository = MockHealthDataRepository()
        let flags = MockMigrationFlagStore(done: [key])

        await run(flags: flags, service: MockNotificationService(), repository: repository)

        #expect(repository.dayDataForDateCalledWith == nil)
    }

    @Test("A later launch survives a scheduling error")
    func setUpOnLaunch_laterLaunchSchedulingThrows_doesNotRequest() async {
        let flags = MockMigrationFlagStore(done: [key])
        let service = MockNotificationService()
        service.authorizationStatusResult = .authorized
        service.scheduleNotificationError = TestError.boom

        await run(flags: flags, service: service, now: Self.laterLaunch)

        #expect(service.scheduleNotificationIdentifiers.count == 1)
        #expect(!service.requestAuthorizationCalled)
    }

    @Test("The flag key is unchanged, so existing users are not prompted again")
    func hasRequestedKey_matchesPersistedKey() {
        #expect(key == "hasRequestedNotificationPermission")
    }

    @Test("Skips the request, and schedules nothing without permission, when permission was already requested")
    func setUpOnLaunch_alreadyRequested_doesNotRequest() async {
        let flags = MockMigrationFlagStore(done: [key])
        let service = MockNotificationService()

        await run(flags: flags, service: service)

        #expect(!service.requestAuthorizationCalled)
        #expect(!service.scheduleNotificationCalled)
        #expect(flags.isDone(key))
    }

    @Test("Requests permission, schedules notifications and sets the flag when granted")
    func setUpOnLaunch_granted_schedulesAndMarksRequested() async {
        let flags = MockMigrationFlagStore()
        let service = MockNotificationService()
        service.requestAuthorizationResult = true
        service.authorizationStatusResult = .authorized

        await run(flags: flags, service: service)

        #expect(service.requestAuthorizationCalled)
        #expect(service.scheduleNotificationCalled)
        #expect(flags.isDone(key))
    }

    @Test("Sets the flag without scheduling when permission is denied")
    func setUpOnLaunch_denied_marksRequestedWithoutScheduling() async {
        let flags = MockMigrationFlagStore()
        let service = MockNotificationService()
        service.requestAuthorizationResult = false

        await run(flags: flags, service: service)

        #expect(service.requestAuthorizationCalled)
        #expect(!service.scheduleNotificationCalled)
        #expect(flags.isDone(key))
    }

    @Test("Sets the flag without scheduling when the permission request throws")
    func setUpOnLaunch_requestThrows_marksRequested() async {
        let flags = MockMigrationFlagStore()
        let service = MockNotificationService()
        service.requestAuthorizationError = TestError.boom

        await run(flags: flags, service: service)

        #expect(!service.scheduleNotificationCalled)
        #expect(flags.isDone(key))
    }

    @Test("Sets the flag when scheduling throws")
    func setUpOnLaunch_schedulingThrows_marksRequested() async {
        let flags = MockMigrationFlagStore()
        let service = MockNotificationService()
        service.authorizationStatusResult = .authorized
        service.scheduleNotificationError = TestError.boom

        await run(flags: flags, service: service)

        #expect(service.scheduleNotificationIdentifiers.count == 1)
        #expect(flags.isDone(key))
    }
}
