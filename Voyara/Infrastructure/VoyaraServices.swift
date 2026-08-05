import Foundation
import MapKit

/// Application composition root for infrastructure dependencies. Production
/// services are the defaults; tests can inject value-type fakes here.
final class VoyaraServices {
    // Dependencies are immutable after composition, preventing a screen from
    // accidentally switching providers halfway through an async operation.
    let placeSearch: any PlaceSearching
    let routeService: any RouteCalculating
    let locationService: LocationService
    let byokManager: BYOKManager
    private let injectedTravelPlanning: (any TravelPlanningService)?

    var travelPlanning: any TravelPlanningService {
        // An injected service wins for previews/tests, then configured BYOK,
        // and finally the deterministic offline provider.
        injectedTravelPlanning ?? byokManager.makeService() ?? MockTravelPlanningService()
    }

    var aiProviderLabel: String {
        // This label is descriptive UI state only; provider selection remains in
        // the travelPlanning fallback chain.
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

extension MKPlacemark {
    /// Produces a compact address without retaining the MapKit placemark.
    var formattedAddress: String {
        [subThoroughfare, thoroughfare, locality, administrativeArea, country]
            .compactMap { $0 }
            .joined(separator: " ")
    }
}
