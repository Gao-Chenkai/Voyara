import Foundation
import MapKit

/// Codable search bounds used to keep MapKit results near the trip destination.
struct SearchRegion: Codable, Hashable, Sendable {
    // Deltas are serialized rather than MKCoordinateRegion so search requests
    // remain Sendable and easy to fake in unit tests.
    var center: Coordinate
    var latitudeDelta: Double
    var longitudeDelta: Double

    var mapKitRegion: MKCoordinateRegion {
        // Convert only at the MapKit call site.
        MKCoordinateRegion(
            center: center.clLocationCoordinate,
            span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        )
    }
}

/// A value-only route result that can be rendered without retaining MKRoute.
struct RouteLeg: Codable, Hashable, Identifiable, Sendable {
    // Polyline coordinates are copied so the view can render after the MapKit
    // request object has gone out of scope.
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
        // A fresh value ID lets SwiftUI draw multiple legs with identical
        // endpoints or distances.
        self.id = id
        self.coordinates = coordinates
        self.distanceMeters = distanceMeters
        self.expectedTravelTime = expectedTravelTime
        self.mode = mode
    }
}

/// Production place lookup. It converts MapKit objects at the boundary so the
/// rest of the app can remain testable with simple PlaceSnapshot values.
struct RealPlaceSearchService: PlaceSearching {
    func search(query: String, around region: SearchRegion? = nil) async throws -> [PlaceSnapshot] {
        // The optional region narrows itinerary searches while allowing the
        // destination form to perform a global search.
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region { request.region = region.mapKitRegion }

        let response = try await MKLocalSearch(request: request).start()
        return response.mapItems.compactMap { item in
            let coordinate = item.placemark.coordinate
            guard CLLocationCoordinate2DIsValid(coordinate), let name = item.name, !name.isEmpty else { return nil }
            // MapKit identifiers are available only on newer SDKs; the model's
            // name/coordinate fallback keeps older deployment targets usable.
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

/// Calculates each consecutive itinerary segment using the selected mode.
struct RealRouteService: RouteCalculating {
    func calculate(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> RouteLeg {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.clLocationCoordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.clLocationCoordinate))
        request.transportType = mode.mapKitTransportType

        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first else { throw RouteServiceError.noRoute }
        // Flatten MKPolyline into Sendable coordinates before returning from
        // the service boundary.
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

/// Domain-level route failure used instead of leaking MapKit response details.
enum RouteServiceError: LocalizedError, Equatable {
    case noRoute

    var errorDescription: String? {
        switch self {
        case .noRoute: return String(localized: "No route is available for this segment.")
        }
    }
}
