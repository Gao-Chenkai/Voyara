import Combine
import CoreLocation
import MapKit

/// Coordinates the map camera, optional user origin, and ordered route legs
/// for one itinerary day.
@MainActor
final class ItineraryMapViewModel: ObservableObject {
    // Published route state is replaced after a load completes; stale partial
    // results remain available when a later segment fails.
    @Published private(set) var routeLegs: [RouteLeg] = []
    @Published private(set) var routeError: String?
    @Published private(set) var isLoadingRoutes = false
    @Published private(set) var origin: Coordinate?
    @Published var locationMessage: String?
    @Published private(set) var region: MKCoordinateRegion?

    let trip: Trip
    let day: ItineraryDay
    private let routeService: any RouteCalculating
    private let locationService: LocationService

    init(
        trip: Trip,
        day: ItineraryDay,
        routeService: any RouteCalculating,
        locationService: LocationService
    ) {
        self.trip = trip
        self.day = day
        self.routeService = routeService
        self.locationService = locationService
    }

    var items: [ItineraryItem] { day.sortedItems }

    var routeTaskKey: String {
        // SwiftUI uses this value to restart route loading when geometry, mode,
        // or the optional origin changes.
        items.map { "\($0.id.uuidString)-\($0.latitude)-\($0.longitude)-\($0.transportModeRaw)" }.joined(separator: "|")
            + "-\(origin?.latitude ?? 0)"
    }

    var routeSummary: String {
        // Summarize all legs rather than exposing MapKit's route objects to the
        // view; this also keeps the mock path identical to production.
        let meters = routeLegs.reduce(0) { $0 + $1.distanceMeters }
        let seconds = routeLegs.reduce(0) { $0 + $1.expectedTravelTime }
        guard !routeLegs.isEmpty else { return String(localized: "Route preview") }
        let distance = meters >= 1000 ? String(format: "%.1f km", meters / 1000) : String(format: "%.0f m", meters)
        return "\(distance) · \(max(1, Int(seconds / 60))) min"
    }

    func updateCamera() {
        // Include the destination anchor even when a day has no activities so
        // an empty itinerary still opens at a useful map position.
        let coordinates = [trip.destinationCoordinate] + items.map(\.coordinate)
        guard let first = coordinates.first else { return }
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        let span = MKCoordinateSpan(
            // Enforce a minimum span so a single-point itinerary does not zoom
            // into an unusably tiny map region.
            latitudeDelta: max(0.04, (latitudes.max()! - latitudes.min()!) * 1.5),
            longitudeDelta: max(0.04, (longitudes.max()! - longitudes.min()!) * 1.5)
        )
        region = MKCoordinateRegion(center: first.clLocationCoordinate, span: span)
    }

    func loadRoutes() async {
        // Build a chain: current location -> first item when available, then
        // each consecutive saved place. Partial legs remain useful on failure.
        guard items.count >= 2 || (origin != nil && !items.isEmpty) else {
            routeLegs = []
            return
        }
        isLoadingRoutes = true
        routeError = nil
        defer { isLoadingRoutes = false }

        var legs: [RouteLeg] = []
        // Start with the device origin when available; otherwise the first item
        // is the anchor and routing begins at the second item.
        var previous = origin ?? items.first!.coordinate
        let startingIndex = origin == nil ? 1 : 0
        do {
            for (index, item) in items.enumerated() where index >= startingIndex {
                let leg = try await routeService.calculate(from: previous, to: item.coordinate, mode: item.transportMode)
                legs.append(leg)
                previous = item.coordinate
            }
            routeLegs = legs
        } catch is CancellationError {
            return
        } catch {
            routeLegs = legs
            routeError = error.localizedDescription
        }
    }

    func useCurrentLocation() async {
        // Location is an optional enhancement; a denied permission never blocks
        // saved-place routing or changes persisted trip data.
        guard let location = await locationService.requestCurrentLocation() else {
            locationMessage = String(localized: "Location is unavailable. You can still route between saved places.")
            return
        }
        origin = location
        updateCamera()
        locationMessage = String(localized: "Using your location for the first route segment.")
    }
}
