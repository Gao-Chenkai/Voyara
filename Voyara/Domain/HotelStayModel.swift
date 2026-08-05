import Foundation
import SwiftData

/// A persisted hotel stay whose cost is allocated across its calendar nights.
/// Coordinates and the MapKit identifier are stored as a snapshot so the trip
/// remains usable even when the original search result is no longer available.
@Model
final class HotelStay: Identifiable {
    // `estimatedCostMinorUnits` represents the whole stay, not a nightly price;
    // allocation is derived only when a day budget is requested.
    var id: UUID
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var mapKitIdentifier: String?
    var checkInDate: Date
    var checkOutDate: Date
    var estimatedCostMinorUnits: Int64?
    var notes: String
    var colorIndex: Int
    var trip: Trip?

    init(
        name: String,
        place: PlaceSnapshot,
        checkInDate: Date,
        checkOutDate: Date,
        estimatedCostMinorUnits: Int64? = nil,
        notes: String = "",
        colorIndex: Int = 0
    ) {
        // Store the place fields instead of retaining MapKit objects in SwiftData.
        self.id = UUID()
        self.name = name
        self.address = place.address
        self.latitude = place.coordinate.latitude
        self.longitude = place.coordinate.longitude
        self.mapKitIdentifier = place.mapKitIdentifier
        self.checkInDate = checkInDate
        self.checkOutDate = checkOutDate
        self.estimatedCostMinorUnits = estimatedCostMinorUnits
        self.notes = notes
        self.colorIndex = colorIndex
    }

    var coordinate: Coordinate { Coordinate(latitude: latitude, longitude: longitude) }

    var nightsCount: Int {
        // Calendar.current is a convenience for display; budget allocation uses
        // Trip.calendar explicitly.
        nights(using: Calendar.current).count
    }

    func nights(using calendar: Calendar) -> [Date] {
        // Check-out is exclusive: a one-night stay from Monday to Tuesday owns
        // Monday's date only. Using the trip calendar also handles DST changes.
        let start = calendar.startOfDay(for: checkInDate)
        let end = calendar.startOfDay(for: checkOutDate)
        guard end > start else { return [] }

        var dates: [Date] = []
        var current = start
        while current < end {
            dates.append(current)
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return dates
    }

    func allocatedCost(for night: Date, using calendar: Calendar) -> Int64 {
        // Divide in minor units and distribute the remainder to the earliest
        // nights so the sum of displayed nightly amounts equals the total.
        guard let total = estimatedCostMinorUnits else { return 0 }
        let stayNights = nights(using: calendar)
        guard let index = stayNights.firstIndex(of: calendar.startOfDay(for: night)), !stayNights.isEmpty else { return 0 }
        let base = total / Int64(stayNights.count)
        let remainder = total % Int64(stayNights.count)
        return base + (Int64(index) < remainder ? 1 : 0)
    }

    func placeSnapshot() -> PlaceSnapshot {
        // Recreate the value boundary when a service or editor needs the saved
        // place without exposing SwiftData internals.
        PlaceSnapshot(
            name: name,
            address: address,
            coordinate: coordinate,
            mapKitIdentifier: mapKitIdentifier
        )
    }
}
