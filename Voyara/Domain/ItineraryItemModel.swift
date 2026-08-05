import Foundation
import SwiftData

/// A user-confirmed itinerary activity. The model keeps raw strings for enum
/// values because SwiftData persists primitive fields more reliably than UI
/// enum wrappers and can recover safely from an unknown future value.
@Model
final class ItineraryItem: Identifiable {
    // Place fields are denormalized intentionally: itinerary rendering should
    // not depend on a live MapKit object or a network request.
    var id: UUID
    var title: String
    var placeName: String
    var address: String
    var latitude: Double
    var longitude: Double
    var mapKitIdentifier: String?
    var scheduledMinute: Int?
    var durationMinutes: Int
    var categoryRaw: String
    var estimatedCostMinorUnits: Int64?
    var transportModeRaw: String
    var notes: String
    var sortIndex: Int
    var day: ItineraryDay?

    init(
        title: String,
        place: PlaceSnapshot,
        scheduledMinute: Int? = nil,
        durationMinutes: Int = 60,
        category: ActivityCategory = .other,
        estimatedCostMinorUnits: Int64? = nil,
        transportMode: TransportMode = .walking,
        notes: String = "",
        sortIndex: Int = 0
    ) {
        // A PlaceSnapshot is the boundary between MapKit/search infrastructure
        // and the local persistence model.
        self.id = UUID()
        self.title = title
        self.placeName = place.name
        self.address = place.address
        self.latitude = place.coordinate.latitude
        self.longitude = place.coordinate.longitude
        self.mapKitIdentifier = place.mapKitIdentifier
        self.scheduledMinute = scheduledMinute
        self.durationMinutes = durationMinutes
        self.categoryRaw = category.rawValue
        self.estimatedCostMinorUnits = estimatedCostMinorUnits
        self.transportModeRaw = transportMode.rawValue
        self.notes = notes
        self.sortIndex = sortIndex
    }

    var coordinate: Coordinate { Coordinate(latitude: latitude, longitude: longitude) }
    var category: ActivityCategory { ActivityCategory(rawValue: categoryRaw) ?? .other }
    var transportMode: TransportMode {
        // Fall back to walking if old data contains a value added by a newer
        // build; this keeps the itinerary readable after an app upgrade.
        get { TransportMode(rawValue: transportModeRaw) ?? .walking }
        set { transportModeRaw = newValue.rawValue }
    }

    var timeLabel: String? {
        // Scheduled minutes are deliberately timezone-free: they represent a
        // local clock position within the trip's destination timezone.
        guard let scheduledMinute else { return nil }
        let hour = scheduledMinute / 60
        let minute = scheduledMinute % 60
        return String(format: "%02d:%02d", hour, minute)
    }

    func placeSnapshot() -> PlaceSnapshot {
        PlaceSnapshot(
            name: placeName,
            address: address,
            coordinate: coordinate,
            mapKitIdentifier: mapKitIdentifier
        )
    }
}
