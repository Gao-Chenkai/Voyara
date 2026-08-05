import Foundation
import MapKit

/// Transport values are shared by persistence, MapKit routing, and AI DTOs.
enum TransportMode: String, CaseIterable, Codable, Identifiable, Sendable {
    // Raw values are part of provider JSON and SwiftData snapshots; changing a
    // case name requires an explicit migration/compatibility decision.
    case walking
    case automobile
    case transit

    var id: String { rawValue }

    var title: String {
        // UI labels are localized here so every picker and route summary uses
        // the same vocabulary.
        switch self {
        case .walking: return String(localized: "Walking")
        case .automobile: return String(localized: "Driving")
        case .transit: return String(localized: "Transit")
        }
    }

    var symbolName: String {
        // SF Symbols keep the category presentation independent of view code.
        switch self {
        case .walking: return "figure.walk"
        case .automobile: return "car.fill"
        case .transit: return "tram.fill"
        }
    }

    var mapKitTransportType: MKDirectionsTransportType {
        // This is the only conversion from the domain enum to MapKit's enum.
        switch self {
        case .walking: return .walking
        case .automobile: return .automobile
        case .transit: return .transit
        }
    }
}
/// Categories intentionally remain a small closed set so filters, symbols,
/// and provider JSON validation stay consistent.
enum ActivityCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case landmark
    case food
    case culture
    case nature
    case shopping
    case stay
    case other

    var id: String { rawValue }

    var title: String {
        // Keep localized copy next to the domain value used by forms and rows.
        switch self {
        case .landmark: return String(localized: "Landmark")
        case .food: return String(localized: "Food")
        case .culture: return String(localized: "Culture")
        case .nature: return String(localized: "Nature")
        case .shopping: return String(localized: "Shopping")
        case .stay: return String(localized: "Stay")
        case .other: return String(localized: "Other")
        }
    }

    var symbolName: String {
        // A stable symbol mapping makes category changes safe for previews and
        // persisted rows that may contain an older category.
        switch self {
        case .landmark: return "building.columns.fill"
        case .food: return "fork.knife"
        case .culture: return "theatermasks.fill"
        case .nature: return "leaf.fill"
        case .shopping: return "bag.fill"
        case .stay: return "bed.double.fill"
        case .other: return "mappin.and.ellipse"
        }
    }
}

/// Non-itemized AI allowances use categories that describe the missing spend.
enum BudgetCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case food
    case transport
    case tickets
    case other

    var id: String { rawValue }

    var title: String {
        // These labels describe unpriced allowances rather than saved places.
        switch self {
        case .food: return String(localized: "Food")
        case .transport: return String(localized: "Transport")
        case .tickets: return String(localized: "Tickets")
        case .other: return String(localized: "Other")
        }
    }

    var symbolName: String {
        // Budget symbols deliberately differ from activity symbols where that
        // makes the source of an estimate clearer in the review sheet.
        switch self {
        case .food: return "fork.knife"
        case .transport: return "car.fill"
        case .tickets: return "ticket.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }
}

/// Sendable coordinate value used at concurrency boundaries instead of
/// passing MapKit reference types between actors/tasks.
struct Coordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        // Convert reference-style MapKit coordinates at the infrastructure
        // boundary into a value safe to send across concurrency domains.
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var clLocationCoordinate: CLLocationCoordinate2D {
        // The reverse adapter is kept here so views/services do not duplicate
        // latitude/longitude construction.
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// The normalized place contract. `mapKitIdentifier` is preferred for exact
/// identity; the coordinate/name fallback supports providers and mocks without
/// a stable MapKit identifier.
struct PlaceSnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var address: String
    var coordinate: Coordinate
    var timeZoneIdentifier: String?
    var mapKitIdentifier: String?

    init(
        id: UUID = UUID(),
        name: String,
        address: String = "",
        coordinate: Coordinate,
        timeZoneIdentifier: String? = nil,
        mapKitIdentifier: String? = nil
    ) {
        // A UUID identifies this snapshot in transient lists; deduplication
        // intentionally uses MapKit identity or normalized location instead.
        self.id = id
        self.name = name
        self.address = address
        self.coordinate = coordinate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.mapKitIdentifier = mapKitIdentifier
    }
}
