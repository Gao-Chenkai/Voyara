import Foundation
import SwiftData

/// The aggregate root for a locally stored trip. Days and hotels are cascaded
/// with the trip, which keeps deletion and backup boundaries explicit.
@Model
final class Trip: Identifiable {
    // Monetary properties use Int64 minor units; dates remain Date values but
    // are always interpreted through timeZoneIdentifier below.
    var id: UUID
    var title: String
    var destinationName: String
    var destinationAddress: String
    var destinationLatitude: Double
    var destinationLongitude: Double
    var startDate: Date
    var endDate: Date
    var timeZoneIdentifier: String
    var budgetMinorUnits: Int64?
    var currencyCode: String
    var notes: String
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \ItineraryDay.trip)
    var days: [ItineraryDay] = []

    @Relationship(deleteRule: .cascade, inverse: \HotelStay.trip)
    var hotels: [HotelStay] = []

    init(
        title: String,
        destination: PlaceSnapshot,
        startDate: Date,
        endDate: Date,
        budgetMinorUnits: Int64? = nil,
        currencyCode: String = "USD",
        notes: String = ""
    ) {
        // A resolved destination supplies both coordinates and the timezone
        // used by every date calculation in the aggregate.
        let timeZoneIdentifier = destination.timeZoneIdentifier ?? TimeZone.current.identifier
        self.id = UUID()
        self.title = title
        self.destinationName = destination.name
        self.destinationAddress = destination.address
        self.destinationLatitude = destination.coordinate.latitude
        self.destinationLongitude = destination.coordinate.longitude
        self.startDate = startDate
        self.endDate = endDate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.budgetMinorUnits = budgetMinorUnits
        self.currencyCode = currencyCode
        self.notes = notes
        self.createdAt = Date()
        self.updatedAt = Date()
        self.days = []
        self.hotels = []

        // Materialize empty days at creation time so the editor can address a
        // day directly instead of creating relationship rows lazily.
        for dayIndex in 0..<Self.dayCount(startDate: startDate, endDate: endDate, timeZoneIdentifier: timeZoneIdentifier) {
            let day = ItineraryDay(dayIndex: dayIndex)
            day.trip = self
            self.days.append(day)
        }
    }

    var destinationCoordinate: Coordinate {
        Coordinate(latitude: destinationLatitude, longitude: destinationLongitude)
    }

    var calendar: Calendar {
        // All itinerary date math uses this calendar; `Calendar.current` would
        // incorrectly reinterpret a trip when the traveler changes locale.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        return calendar
    }

    var sortedDays: [ItineraryDay] {
        // Relationship order is not a persistence contract, so every consumer
        // receives an explicit dayIndex ordering.
        days.sorted { $0.dayIndex < $1.dayIndex }
    }

    var sortedHotels: [HotelStay] {
        // Timeline order follows check-in rather than insertion order.
        hotels.sorted { $0.checkInDate < $1.checkInDate }
    }

    var dayCount: Int {
        // Recompute from dates so the value cannot drift after an edit.
        Self.dayCount(startDate: startDate, endDate: endDate, timeZoneIdentifier: timeZoneIdentifier)
    }

    func date(for dayIndex: Int) -> Date {
        // Day zero starts at the destination's local midnight.
        calendar.date(byAdding: .day, value: dayIndex, to: calendar.startOfDay(for: startDate)) ?? startDate
    }

    func totalEstimatedCostMinorUnits() -> Int64 {
        // Keep money as integer minor units to avoid floating-point rounding in
        // persistence, budget progress, and nightly hotel allocation.
        let activityCost = days.flatMap(\.items).reduce(0) { $0 + ($1.estimatedCostMinorUnits ?? 0) }
        let hotelCost = hotels.reduce(0) { $0 + ($1.estimatedCostMinorUnits ?? 0) }
        let aiAdditionalCost = days.reduce(0) { $0 + ($1.aiEstimatedAdditionalCostMinorUnits ?? 0) }
        return activityCost + hotelCost + aiAdditionalCost
    }

    func estimatedCost(for day: ItineraryDay) -> Int64 {
        // Hotel cost is allocated to the selected night and combined with that
        // day's activities and AI allowance.
        let activityCost = day.items.reduce(0) { $0 + ($1.estimatedCostMinorUnits ?? 0) }
        let hotelCost = hotels.reduce(0) { $0 + $1.allocatedCost(for: date(for: day.dayIndex), using: calendar) }
        return activityCost + hotelCost + (day.aiEstimatedAdditionalCostMinorUnits ?? 0)
    }

    func synchronizeDays() -> [ItineraryDay] {
        // Date edits can grow or shrink the day count. Shrinking intentionally
        // removes only trailing days; the editor asks for confirmation first
        // when those days contain activities.
        let targetCount = dayCount
        if days.count < targetCount {
            for index in days.count..<targetCount {
                let day = ItineraryDay(dayIndex: index)
                day.trip = self
                days.append(day)
            }
        } else if days.count > targetCount {
            days.sort { $0.dayIndex < $1.dayIndex }
            days = Array(days.prefix(targetCount))
        }
        days.sort { $0.dayIndex < $1.dayIndex }
        for (index, day) in days.enumerated() { day.dayIndex = index }
        updatedAt = Date()
        return days
    }

    private static func dayCount(startDate: Date, endDate: Date, timeZoneIdentifier: String) -> Int {
        // This private implementation mirrors the public helper while keeping
        // model initialization independent from another model type.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        return max(1, (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1)
    }
}
