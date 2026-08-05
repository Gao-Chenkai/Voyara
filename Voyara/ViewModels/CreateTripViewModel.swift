import Combine
import Foundation
import SwiftData

/// Form state for creating the trip aggregate. Search results are transient;
/// only the selected PlaceSnapshot crosses into persistence.
@MainActor
final class CreateTripViewModel: ObservableObject {
    // Search/results flags are transient and may be cleared on cancellation;
    // selectedPlace remains the explicit commit candidate.
    @Published var title = ""
    @Published var destinationQuery = ""
    @Published private(set) var selectedPlace: PlaceSnapshot?
    @Published private(set) var searchResults: [PlaceSnapshot] = []
    @Published var startDate: Date
    @Published var endDate: Date
    @Published var budget = ""
    @Published var currencyCode = "USD"
    @Published var notes = ""
    @Published var errorMessage: String?
    @Published private(set) var isSearching = false

    private let placeSearch: any PlaceSearching

    init(placeSearch: any PlaceSearching, calendar: Calendar = .current) {
        self.placeSearch = placeSearch
        let start = calendar.startOfDay(for: Date())
        // Default to a short editable trip while preserving local midnight.
        startDate = start
        endDate = calendar.date(byAdding: .day, value: 3, to: start) ?? start
    }

    var selectedPlaceName: String? { selectedPlace?.name }

    func searchPlaces() async {
        // Avoid querying for the already selected result and debounce/length
        // filtering is handled by the view's task modifier.
        guard selectedPlace?.name != destinationQuery,
              destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
            searchResults = []
            return
        }

        isSearching = true
        // Always clear the busy state, including thrown search/cancellation
        // paths, so the form cannot remain permanently disabled.
        defer { isSearching = false }
        do {
            searchResults = try await placeSearch.search(query: destinationQuery, around: nil)
        } catch is CancellationError {
            return
        } catch {
            searchResults = []
        }
    }

    func select(place: PlaceSnapshot) {
        // Selecting a result, rather than accepting arbitrary text, guarantees
        // the new trip has coordinates and a destination timezone.
        selectedPlace = place
        destinationQuery = place.name
        searchResults = []
    }

    func save(using context: ModelContext) throws {
        // Validate before insertion so ModelContext never observes an invalid
        // draft or a trip missing its initial day rows.
        let input = try TripDraftInput(
            title: title.isEmpty ? (selectedPlace?.name ?? "") : title,
            destination: selectedPlace,
            startDate: startDate,
            endDate: endDate,
            budgetMinorUnits: parsedBudget,
            currencyCode: currencyCode,
            notes: notes
        ).validated()

        guard let destination = input.destination else {
            throw TripValidationError.missingDestination
        }

        let trip = Trip(
            title: input.title,
            destination: destination,
            startDate: input.startDate,
            endDate: input.endDate,
            budgetMinorUnits: input.budgetMinorUnits,
            currencyCode: input.currencyCode,
            notes: input.notes
        )
        context.insert(trip)
        trip.days.forEach(context.insert)
        try context.save()
    }

    private var parsedBudget: Int64? {
        // Convert user-facing decimal currency to integer minor units once at
        // the form boundary; invalid input stays optional instead of crashing.
        guard let decimal = Decimal(string: budget.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else {
            return nil
        }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}
