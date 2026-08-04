import CoreLocation
import Combine
import Foundation
import MapKit

protocol PlaceSearching: Sendable {
    func search(query: String, around region: SearchRegion?) async throws -> [PlaceSnapshot]
}

protocol RouteCalculating: Sendable {
    func calculate(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> RouteLeg
}

protocol TravelPlanningService: Sendable {
    func generatePlan(request: TravelPlanningRequest) async throws -> ItineraryDraft
    func optimizeDay(request: DayOptimizationRequest) async throws -> DayOptimizationDraft
    func estimateBudget(request: BudgetEstimateRequest) async throws -> BudgetEstimateDraft
}

struct SearchRegion: Codable, Hashable, Sendable {
    var center: Coordinate
    var latitudeDelta: Double
    var longitudeDelta: Double

    var mapKitRegion: MKCoordinateRegion {
        MKCoordinateRegion(
            center: center.clLocationCoordinate,
            span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        )
    }
}

struct RouteLeg: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var coordinates: [Coordinate]
    var distanceMeters: Double
    var expectedTravelTime: TimeInterval
    var mode: TransportMode

    init(
        id: UUID = UUID(),
        coordinates: [Coordinate],
        distanceMeters: Double,
        expectedTravelTime: TimeInterval,
        mode: TransportMode
    ) {
        self.id = id
        self.coordinates = coordinates
        self.distanceMeters = distanceMeters
        self.expectedTravelTime = expectedTravelTime
        self.mode = mode
    }
}

struct RealPlaceSearchService: PlaceSearching {
    func search(query: String, around region: SearchRegion? = nil) async throws -> [PlaceSnapshot] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region { request.region = region.mapKitRegion }

        let response = try await MKLocalSearch(request: request).start()
        return response.mapItems.compactMap { item in
            let coordinate = item.placemark.coordinate
            guard CLLocationCoordinate2DIsValid(coordinate), let name = item.name, !name.isEmpty else { return nil }
            let mapKitIdentifier: String?
            if #available(iOS 18.0, *) {
                mapKitIdentifier = item.identifier?.rawValue
            } else {
                mapKitIdentifier = nil
            }
            return PlaceSnapshot(
                name: name,
                address: item.placemark.formattedAddress,
                coordinate: Coordinate(coordinate),
                timeZoneIdentifier: item.placemark.timeZone?.identifier,
                mapKitIdentifier: mapKitIdentifier
            )
        }
    }
}

struct RealRouteService: RouteCalculating {
    func calculate(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> RouteLeg {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.clLocationCoordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.clLocationCoordinate))
        request.transportType = mode.mapKitTransportType

        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first else { throw RouteServiceError.noRoute }
        let points = route.polyline.points()
        let coordinates = (0..<route.polyline.pointCount).map { index in
            Coordinate(points[index].coordinate)
        }
        return RouteLeg(
            coordinates: coordinates,
            distanceMeters: route.distance,
            expectedTravelTime: route.expectedTravelTime,
            mode: mode
        )
    }
}

enum RouteServiceError: LocalizedError, Equatable {
    case noRoute

    var errorDescription: String? {
        switch self {
        case .noRoute: return String(localized: "No route is available for this segment.")
        }
    }
}

struct TravelPlanningRequest: Codable, Hashable, Sendable {
    var destinationName: String
    var startDate: Date
    var endDate: Date
    var interests: [String]
    var pace: String
    var budgetMinorUnits: Int64?
    var currencyCode: String
    var notes: String
    /// Number of local destination days the plan must cover.
    var dayCount: Int = 1
    /// Existing places are sent as context so a provider can avoid reusing them.
    var existingItems: [ExistingActivitySnapshot] = []
}

struct ActivitySuggestion: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var dayIndex: Int
    var title: String
    var searchQuery: String
    var scheduledMinute: Int?
    var durationMinutes: Int
    var category: ActivityCategory
    var estimatedCostMinorUnits: Int64?
    var transportMode: TransportMode
    var notes: String

    init(
        id: UUID = UUID(),
        dayIndex: Int,
        title: String,
        searchQuery: String,
        scheduledMinute: Int? = nil,
        durationMinutes: Int = 60,
        category: ActivityCategory = .other,
        estimatedCostMinorUnits: Int64? = nil,
        transportMode: TransportMode = .walking,
        notes: String = ""
    ) {
        self.id = id
        self.dayIndex = dayIndex
        self.title = title
        self.searchQuery = searchQuery
        self.scheduledMinute = scheduledMinute
        self.durationMinutes = durationMinutes
        self.category = category
        self.estimatedCostMinorUnits = estimatedCostMinorUnits
        self.transportMode = transportMode
        self.notes = notes
    }
}

struct ItineraryDraft: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var summary: String
    var suggestions: [ActivitySuggestion]
}

struct DayOptimizationRequest: Codable, Hashable, Sendable {
    var destinationName: String
    var dayIndex: Int
    var existingItems: [ExistingActivitySnapshot]
    var notes: String
    /// All trip activities, not just the selected day, for cross-day de-duplication.
    var allTripItems: [ExistingActivitySnapshot] = []
}

struct ExistingActivitySnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var scheduledMinute: Int?
    var category: ActivityCategory
    var dayIndex: Int = 0
    var placeName: String = ""
}

enum DraftChangeKind: String, Codable, Sendable {
    case add
    case update
    case move
    case remove
}

struct DraftChange: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var kind: DraftChangeKind
    var targetItemID: UUID?
    var dayIndex: Int
    var suggestion: ActivitySuggestion?
    var detail: String
}

struct DayOptimizationDraft: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var summary: String
    var changes: [DraftChange]
}

struct BudgetActivitySnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var category: ActivityCategory
    var estimatedCostMinorUnits: Int64?
}

struct BudgetDaySnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: Int { dayIndex }
    var dayIndex: Int
    var dateLabel: String
    var activities: [BudgetActivitySnapshot]
}

struct BudgetHotelSnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var nights: Int
    var estimatedCostMinorUnits: Int64?
}

struct BudgetEstimateRequest: Codable, Hashable, Sendable {
    var destinationName: String
    var currencyCode: String
    var budgetMinorUnits: Int64?
    var days: [BudgetDaySnapshot]
    var hotels: [BudgetHotelSnapshot]
    var notes: String
}

struct ActivityBudgetEstimate: Hashable, Identifiable, Sendable {
    var id: UUID
    var itemID: UUID
    var amountMinorUnits: Int64
    var rationale: String
}

struct HotelBudgetEstimate: Hashable, Identifiable, Sendable {
    var id: UUID
    var hotelID: UUID
    var amountMinorUnits: Int64
    var rationale: String
}

struct DailyBudgetEstimate: Hashable, Identifiable, Sendable {
    var id: UUID
    var dayIndex: Int
    var category: BudgetCategory
    var title: String
    var amountMinorUnits: Int64
    var rationale: String
}

struct BudgetEstimateDraft: Hashable, Identifiable, Sendable {
    var id: UUID
    var summary: String
    var activityEstimates: [ActivityBudgetEstimate]
    var hotelEstimates: [HotelBudgetEstimate]
    var dailyEstimates: [DailyBudgetEstimate]

    var estimatedAdditionalCostMinorUnits: Int64 {
        activityEstimates.reduce(0) { $0 + $1.amountMinorUnits }
            + hotelEstimates.reduce(0) { $0 + $1.amountMinorUnits }
            + dailyEstimates.reduce(0) { $0 + $1.amountMinorUnits }
    }
}

struct MockTravelPlanningService: TravelPlanningService {
    func generatePlan(request: TravelPlanningRequest) async throws -> ItineraryDraft {
        try await Task.sleep(nanoseconds: 180_000_000)
        try Task.checkCancellation()

        let destination = request.destinationName
        let suggestions = [
            ActivitySuggestion(
                dayIndex: 0,
                title: String(localized: "Historic center walk"),
                searchQuery: "\(destination) historic center",
                scheduledMinute: 9 * 60,
                durationMinutes: 120,
                category: .landmark,
                notes: String(localized: "Start gently and orient yourself in the city.")
            ),
            ActivitySuggestion(
                dayIndex: 0,
                title: String(localized: "Local lunch"),
                searchQuery: "\(destination) local restaurant",
                scheduledMinute: 12 * 60 + 30,
                durationMinutes: 90,
                category: .food,
                estimatedCostMinorUnits: 2400,
                notes: String(localized: "Leave room for a relaxed meal.")
            ),
            ActivitySuggestion(
                dayIndex: min(1, max(0, dateDayCount(start: request.startDate, end: request.endDate) - 1)),
                title: String(localized: "Museum afternoon"),
                searchQuery: "\(destination) museum",
                scheduledMinute: 14 * 60,
                durationMinutes: 150,
                category: .culture,
                estimatedCostMinorUnits: 1800
            )
        ]

        return ItineraryDraft(
            id: UUID(),
            summary: String(localized: "A balanced first draft with landmarks, local food and culture."),
            suggestions: suggestions
        )
    }

    func optimizeDay(request: DayOptimizationRequest) async throws -> DayOptimizationDraft {
        try await Task.sleep(nanoseconds: 160_000_000)
        try Task.checkCancellation()

        let suggestion = ActivitySuggestion(
            dayIndex: request.dayIndex,
            title: String(localized: "A nearby coffee pause"),
            searchQuery: "\(request.destinationName) cafe",
            scheduledMinute: 16 * 60 + 30,
            durationMinutes: 45,
            category: .food,
            estimatedCostMinorUnits: 800,
            notes: String(localized: "A short reset keeps the afternoon flexible.")
        )
        let change = DraftChange(
            id: UUID(),
            kind: .add,
            targetItemID: nil,
            dayIndex: request.dayIndex,
            suggestion: suggestion,
            detail: String(localized: "Add a short break after the current afternoon activities.")
        )
        return DayOptimizationDraft(
            id: UUID(),
            summary: String(localized: "One small change keeps this day comfortable and flexible."),
            changes: [change]
        )
    }

    func estimateBudget(request: BudgetEstimateRequest) async throws -> BudgetEstimateDraft {
        try await Task.sleep(nanoseconds: 180_000_000)
        try Task.checkCancellation()

        let activityEstimates = request.days
            .flatMap(\.activities)
            .filter { $0.estimatedCostMinorUnits == nil }
            .map { activity in
                ActivityBudgetEstimate(
                    id: UUID(),
                    itemID: activity.id,
                    amountMinorUnits: activity.category == .food ? 2400 : 1800,
                    rationale: String(localized: "A realistic allowance for this activity.")
                )
            }
        let hotelEstimates = request.hotels
            .filter { $0.estimatedCostMinorUnits == nil && $0.nights > 0 }
            .map { hotel in
                HotelBudgetEstimate(
                    id: UUID(),
                    hotelID: hotel.id,
                    amountMinorUnits: Int64(hotel.nights) * 12_000,
                    rationale: String(localized: "A mid-range nightly estimate for this stay.")
                )
            }
        let dailyEstimates = request.days.map { day in
            DailyBudgetEstimate(
                id: UUID(),
                dayIndex: day.dayIndex,
                category: .transport,
                title: String(localized: "Local transport and small extras"),
                amountMinorUnits: 1_500,
                rationale: String(localized: "A flexible daily allowance outside the saved activities.")
            )
        }

        return BudgetEstimateDraft(
            id: UUID(),
            summary: String(localized: "A conservative estimate for unpriced activities, stays and everyday travel."),
            activityEstimates: activityEstimates,
            hotelEstimates: hotelEstimates,
            dailyEstimates: dailyEstimates
        )
    }

    private func dateDayCount(start: Date, end: Date) -> Int {
        max(1, Calendar.current.dateComponents([.day], from: start, to: end).day.map { $0 + 1 } ?? 1)
    }
}

struct MockPlaceSearchService: PlaceSearching {
    var results: [PlaceSnapshot]

    func search(query: String, around region: SearchRegion? = nil) async throws -> [PlaceSnapshot] {
        results.filter { result in
            query.isEmpty || result.name.localizedCaseInsensitiveContains(query) || result.address.localizedCaseInsensitiveContains(query)
        }
    }
}

struct MockRouteService: RouteCalculating {
    var result: RouteLeg

    func calculate(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> RouteLeg {
        result
    }
}

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    private var continuation: CheckedContinuation<Coordinate?, Never>?

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    func requestCurrentLocation() async -> Coordinate? {
        switch manager.authorizationStatus {
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        case .authorizedAlways, .authorizedWhenInUse:
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
                manager.requestLocation()
            }
        default:
            return nil
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestLocation()
        } else if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            continuation?.resume(returning: nil)
            continuation = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        continuation?.resume(returning: locations.last.map { Coordinate($0.coordinate) })
        continuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        continuation?.resume(returning: nil)
        continuation = nil
    }
}

final class VoyaraServices {
    let placeSearch: any PlaceSearching
    let routeService: any RouteCalculating
    let locationService: LocationService
    let byokManager: BYOKManager
    private let injectedTravelPlanning: (any TravelPlanningService)?

    var travelPlanning: any TravelPlanningService {
        injectedTravelPlanning ?? byokManager.makeService() ?? MockTravelPlanningService()
    }

    var aiProviderLabel: String {
        if injectedTravelPlanning != nil { return String(localized: "Injected test provider") }
        return byokManager.isConfigured ? String(localized: "BYOK active") : String(localized: "Demo AI")
    }

    init(
        placeSearch: any PlaceSearching = RealPlaceSearchService(),
        routeService: any RouteCalculating = RealRouteService(),
        locationService: LocationService = LocationService(),
        travelPlanning: (any TravelPlanningService)? = nil,
        byokManager: BYOKManager = BYOKManager()
    ) {
        self.placeSearch = placeSearch
        self.routeService = routeService
        self.locationService = locationService
        self.injectedTravelPlanning = travelPlanning
        self.byokManager = byokManager
    }
}

private extension MKPlacemark {
    var formattedAddress: String {
        [subThoroughfare, thoroughfare, locality, administrativeArea, country]
            .compactMap { $0 }
            .joined(separator: " ")
    }
}
