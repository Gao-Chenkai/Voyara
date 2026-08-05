import XCTest
@testable import Voyara

@MainActor
final class MVVMViewModelTests: XCTestCase {
    func testCreateTripViewModelSearchUsesInjectedService() async {
        let place = PlaceSnapshot(
            name: "Kyoto Museum",
            address: "Kyoto",
            coordinate: Coordinate(latitude: 35.0116, longitude: 135.7681)
        )
        let viewModel = CreateTripViewModel(placeSearch: MockPlaceSearchService(results: [place]))
        viewModel.destinationQuery = "Museum"

        await viewModel.searchPlaces()

        XCTAssertEqual(viewModel.searchResults, [place])
        XCTAssertFalse(viewModel.isSearching)
    }

    func testTripDetailViewModelOwnsSelectionState() {
        let destination = PlaceSnapshot(
            name: "Kyoto",
            coordinate: Coordinate(latitude: 35.0116, longitude: 135.7681),
            timeZoneIdentifier: "Asia/Tokyo"
        )
        let calendar = TimeZone(identifier: "Asia/Tokyo").map {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = $0
            return calendar
        }!
        let startDate = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        let trip = Trip(
            title: "Kyoto",
            destination: destination,
            startDate: startDate,
            endDate: calendar.date(byAdding: .day, value: 2, to: startDate)!
        )
        let viewModel = TripDetailViewModel(trip: trip)

        viewModel.select(dayIndex: 1)

        XCTAssertEqual(viewModel.selectedDayIndex, 1)
        XCTAssertEqual(viewModel.selectedDay?.dayIndex, 1)
        XCTAssertTrue(viewModel.shouldGenerateFullPlan)
    }
}
