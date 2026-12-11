//
//  DataMigrationTests+ICloudMerge.swift
//  HealthTrackerTests
//
//  migrateToICloudDrive() against an iCloud file another device already wrote (#254).
//

import Foundation
@testable import HealthTracker
import Testing

@MainActor
struct DataMigrationICloudMergeTests {
    private let flags = MockMigrationFlagStore()
    private let legacy = MockLocalDataSource()
    private let cloud = MockLocalDataSource()

    /// Midnight and 1 AM of the same calendar day in the runner's time zone.
    private var dayStart: Date {
        Calendar.current.startOfDay(for: TestDataBuilder.fixedDate)
    }

    private var sameDayLater: Date {
        dayStart.addingTimeInterval(3600)
    }

    private func migrate() {
        DataMigration(
            legacySource: legacy,
            cloudSource: cloud,
            flags: flags,
            backUp: { true },
            logger: MockLogger()
        ).migrateToICloudDrive()
    }

    @Test("Legacy days merge into the days already in iCloud, and the iCloud day wins a date clash")
    func migrateToICloudDrive_mergesIntoExistingCloudDays() throws {
        let cloudDay = try #require(TestDataBuilder.makeRecordedOptimalDay(date: dayStart))
        let clashingLegacyDay = try #require(TestDataBuilder.makeRecordedPoorDay(date: sameDayLater))
        let legacyOnlyDay = try #require(
            TestDataBuilder.makeRecordedModerateDay(date: dayStart.addingTimeInterval(86400))
        )
        legacy.loadResult = [clashingLegacyDay, legacyOnlyDay]
        cloud.loadResult = [cloudDay]
        cloud.saveUpdatesLoadResult = true

        migrate()

        #expect(cloud.saveCalledWith == [cloudDay, legacyOnlyDay])
        #expect(flags.clearLegacyStoreCalled)
        #expect(flags.isDone(DataMigration.iCloudMigrationKey))
    }

    @Test("When iCloud already holds every legacy date, nothing is saved and the migration completes")
    func migrateToICloudDrive_skipsSave_whenEveryLegacyDayClashes() throws {
        let cloudDay = try #require(TestDataBuilder.makeRecordedOptimalDay(date: dayStart))
        legacy.loadResult = try [#require(TestDataBuilder.makeRecordedPoorDay(date: sameDayLater))]
        cloud.loadResult = [cloudDay]

        migrate()

        #expect(cloud.saveCalledWith == nil)
        #expect(flags.clearLegacyStoreCalled)
        #expect(flags.isDone(DataMigration.iCloudMigrationKey))
    }

    @Test("When the save leaves iCloud without the legacy days, the legacy store is kept for a retry")
    func migrateToICloudDrive_keepsLegacyStore_whenSaveWritesNothing() throws {
        legacy.loadResult = try [#require(TestDataBuilder.makeRecordedPoorDay(date: dayStart))]
        // saveUpdatesLoadResult stays false: the next load still finds no days, as after a skipped save

        migrate()

        #expect(cloud.saveCalledWith != nil)
        #expect(!flags.clearLegacyStoreCalled)
        #expect(!flags.isDone(DataMigration.iCloudMigrationKey))
    }
}
