//
//  HealthTrackerApp.swift
//  HealthTracker
//
//  Created by Gustavo Araujo Santos on 10/18/25.
//

import SwiftUI

@main
struct HealthTrackerApp: App {
    init() {
        Self.startUp(
            isTesting: UITestingSupport.skipsStartup,
            migrate: DataMigration.migrateIfNeeded,
            requestPermission: {
                await NotificationPermissionManager.setUpOnLaunch(repository: HealthDataRepository(), now: Date())
            }
        )
    }

    /// Production startup: runs data migrations, then requests notification permission on first launch
    /// and tops up the reminders.
    /// Does nothing when `isTesting`; returns the permission request's task otherwise.
    @discardableResult
    static func startUp(
        isTesting: Bool,
        migrate: () -> Void,
        requestPermission: @escaping () async -> Void
    ) -> Task<Void, Never>? {
        guard !isTesting else { return nil }
        migrate()
        return Task { await requestPermission() }
    }

    var body: some Scene {
        WindowGroup {
            // The unit-test host shows no UI, so it never wires the production repository
            if !UITestingSupport.isHostingUnitTests {
                MainView()
            }
        }
    }
}
