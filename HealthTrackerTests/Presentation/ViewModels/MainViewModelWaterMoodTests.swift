//
//  MainViewModelWaterMoodTests.swift
//  HealthTrackerTests
//

import Foundation
@testable import HealthTracker
import Testing

@MainActor
struct MainViewModelWaterMoodTests {
    private func createViewModel() -> (viewModel: MainViewModel,
                                       mockRepository: MockHealthDataRepository)
    {
        let mockRepository = MockHealthDataRepository()
        let mockLogger = MockLogger()
        let mockNotificationService = MockNotificationService()
        let viewModel = MainViewModel(
            loadUseCase: LoadDayDataUseCase(repository: mockRepository, logger: mockLogger),
            saveUseCase: SaveDayDataUseCase(repository: mockRepository, logger: mockLogger),
            cancelNotificationsUseCase: CancelNotificationsUseCase(
                notificationService: mockNotificationService, logger: mockLogger
            ),
            logger: mockLogger
        )
        return (viewModel, mockRepository)
    }

    @Test func updateWater_updatesCurrentDay() {
        let (viewModel, mockRepository) = createViewModel()
        mockRepository.loadAllDaysResult = []
        viewModel.loadData()
        viewModel.selectedDate = TestDataBuilder.fixedDate
        viewModel.updateWater(1.5)
        #expect(viewModel.currentDayData?.water == 1.5)
        #expect(mockRepository.saveCalledWithDays != nil)
    }

    @Test func updateWater_zeroRemovesWater() {
        let (viewModel, mockRepository) = createViewModel()
        mockRepository.loadAllDaysResult = []
        viewModel.loadData()
        viewModel.selectedDate = TestDataBuilder.fixedDate
        viewModel.updateWater(2.0)
        viewModel.updateWater(0)
        #expect(viewModel.currentDayData?.water == nil)
    }

    /// `Slider(step: 0.1)` values are multiples of 0.1 in `Double`, which can land just under the decimal
    /// the card shows; stored as-is, 1.8 L would rate below the 1.8 L optimal threshold.
    @Test(arguments: [
        (1.7999999999999998, 1.8),
        (0.9999999999999999, 1.0),
        (1.7000000000000002, 1.7)
    ])
    func updateWater_roundsSliderValueToTwoDecimals(sliderValue: Double, stored: Double) {
        let (viewModel, mockRepository) = createViewModel()
        mockRepository.loadAllDaysResult = []
        viewModel.loadData()
        viewModel.selectedDate = TestDataBuilder.fixedDate
        viewModel.updateWater(sliderValue)
        #expect(viewModel.currentDayData?.water == stored)
    }

    @Test func updateWater_atOptimalThresholdFromSlider_ratesDayOptimal() throws {
        let (viewModel, mockRepository) = createViewModel()
        var day = TestDataBuilder.makeOptimalDay()
        day.water = nil
        mockRepository.loadAllDaysResult = try [#require(RecordedDayData(day))]
        viewModel.selectedDate = day.date
        viewModel.loadData()
        viewModel.updateWater(1.7999999999999998)
        #expect(viewModel.currentDayStatus == .optimal)
    }

    @Test func waterIntake_getter_returnsCurrentWater() {
        let (viewModel, mockRepository) = createViewModel()
        mockRepository.loadAllDaysResult = []
        viewModel.loadData()
        viewModel.selectedDate = TestDataBuilder.fixedDate
        viewModel.updateWater(2.5)
        #expect(viewModel.waterIntake == 2.5)
    }

    @Test func waterIntake_getter_returnsZero_whenNil() {
        let (viewModel, mockRepository) = createViewModel()
        mockRepository.loadAllDaysResult = []
        viewModel.loadData()
        viewModel.selectedDate = TestDataBuilder.fixedDate
        #expect(viewModel.waterIntake == 0)
    }

    @Test func updateMood_updatesCurrentDay() {
        let (viewModel, mockRepository) = createViewModel()
        mockRepository.loadAllDaysResult = []
        viewModel.loadData()
        viewModel.selectedDate = TestDataBuilder.fixedDate
        viewModel.updateMood(.good)
        #expect(viewModel.currentDayData?.mood == .good)
        #expect(mockRepository.saveCalledWithDays != nil)
    }

    @Test func updateMood_changesMood() {
        let (viewModel, mockRepository) = createViewModel()
        mockRepository.loadAllDaysResult = []
        viewModel.loadData()
        viewModel.selectedDate = TestDataBuilder.fixedDate
        viewModel.updateMood(.good)
        viewModel.updateMood(.sad)
        #expect(viewModel.currentDayData?.mood == .sad)
    }
}
