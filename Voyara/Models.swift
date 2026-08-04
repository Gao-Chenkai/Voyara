import Foundation
import MapKit
import SwiftData

enum TransportMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case walking
    case automobile
    case transit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .walking: return String(localized: "Walking")
        case .automobile: return String(localized: "Driving")
        case .transit: return String(localized: "Transit")
        }
    }

    var symbolName: String {
        switch self {
        case .walking: return "figure.walk"
        case .automobile: return "car.fill"
        case .transit: return "tram.fill"
        }
    }

    var mapKitTransportType: MKDirectionsTransportType {
        switch self {
        case .walking: return .walking
        case .automobile: return .automobile
        case .transit: return .transit
        }
    }
}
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

enum BudgetCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case food
    case transport
    case tickets
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .food: return String(localized: "Food")
        case .transport: return String(localized: "Transport")
        case .tickets: return String(localized: "Tickets")
        case .other: return String(localized: "Other")
        }
    }

    var symbolName: String {
        switch self {
        case .food: return "fork.knife"
        case .transport: return "car.fill"
        case .tickets: return "ticket.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }
}

struct Coordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var clLocationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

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
        self.id = id
        self.name = name
        self.address = address
        self.coordinate = coordinate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.mapKitIdentifier = mapKitIdentifier
    }
}

@Model
final class Trip: Identifiable {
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
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        return calendar
    }

    var sortedDays: [ItineraryDay] {
        days.sorted { $0.dayIndex < $1.dayIndex }
    }

    var sortedHotels: [HotelStay] {
        hotels.sorted { $0.checkInDate < $1.checkInDate }
    }

    var dayCount: Int {
        Self.dayCount(startDate: startDate, endDate: endDate, timeZoneIdentifier: timeZoneIdentifier)
    }

    func date(for dayIndex: Int) -> Date {
        calendar.date(byAdding: .day, value: dayIndex, to: calendar.startOfDay(for: startDate)) ?? startDate
    }

    func totalEstimatedCostMinorUnits() -> Int64 {
        let activityCost = days.flatMap(\.items).reduce(0) { $0 + ($1.estimatedCostMinorUnits ?? 0) }
        let hotelCost = hotels.reduce(0) { $0 + ($1.estimatedCostMinorUnits ?? 0) }
        let aiAdditionalCost = days.reduce(0) { $0 + ($1.aiEstimatedAdditionalCostMinorUnits ?? 0) }
        return activityCost + hotelCost + aiAdditionalCost
    }

    func estimatedCost(for day: ItineraryDay) -> Int64 {
        let activityCost = day.items.reduce(0) { $0 + ($1.estimatedCostMinorUnits ?? 0) }
        let hotelCost = hotels.reduce(0) { $0 + $1.allocatedCost(for: date(for: day.dayIndex), using: calendar) }
        return activityCost + hotelCost + (day.aiEstimatedAdditionalCostMinorUnits ?? 0)
    }

    func synchronizeDays() -> [ItineraryDay] {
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
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        return max(1, (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1)
    }
}

@Model
final class ItineraryDay: Identifiable {
    var id: UUID
    var dayIndex: Int
    var notes: String
    var aiEstimatedAdditionalCostMinorUnits: Int64?
    var aiBudgetNotes: String?
    var trip: Trip?

    @Relationship(deleteRule: .cascade, inverse: \ItineraryItem.day)
    var items: [ItineraryItem] = []

    init(dayIndex: Int, notes: String = "") {
        self.id = UUID()
        self.dayIndex = dayIndex
        self.notes = notes
        self.aiEstimatedAdditionalCostMinorUnits = nil
        self.aiBudgetNotes = nil
        self.items = []
    }

    var sortedItems: [ItineraryItem] {
        items.sorted {
            switch ($0.scheduledMinute, $1.scheduledMinute) {
            case let (left?, right?):
                if left != right { return left < right }
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
            return $0.sortIndex < $1.sortIndex
        }
    }

    func normalizeSortIndexes() {
        for (index, item) in sortedItems.enumerated() { item.sortIndex = index }
    }
}

@Model
final class HotelStay: Identifiable {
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
        nights(using: Calendar.current).count
    }

    func nights(using calendar: Calendar) -> [Date] {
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
        guard let total = estimatedCostMinorUnits else { return 0 }
        let stayNights = nights(using: calendar)
        guard let index = stayNights.firstIndex(of: calendar.startOfDay(for: night)), !stayNights.isEmpty else { return 0 }
        let base = total / Int64(stayNights.count)
        let remainder = total % Int64(stayNights.count)
        return base + (Int64(index) < remainder ? 1 : 0)
    }

    func placeSnapshot() -> PlaceSnapshot {
        PlaceSnapshot(
            name: name,
            address: address,
            coordinate: coordinate,
            mapKitIdentifier: mapKitIdentifier
        )
    }
}

@Model
final class ItineraryItem: Identifiable {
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
        get { TransportMode(rawValue: transportModeRaw) ?? .walking }
        set { transportModeRaw = newValue.rawValue }
    }

    var timeLabel: String? {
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

enum TripValidationError: LocalizedError, Equatable {
    case emptyTitle
    case missingDestination
    case endBeforeStart
    case invalidBudget

    var errorDescription: String? {
        switch self {
        case .emptyTitle: return String(localized: "Please enter a trip name.")
        case .missingDestination: return String(localized: "Choose a destination from the search results.")
        case .endBeforeStart: return String(localized: "The end date must be on or after the start date.")
        case .invalidBudget: return String(localized: "Budget must be a positive amount.")
        }
    }
}

enum HotelValidationError: LocalizedError, Equatable {
    case emptyName
    case missingPlace
    case checkoutBeforeCheckin
    case invalidCost

    var errorDescription: String? {
        switch self {
        case .emptyName: return String(localized: "Please enter a hotel name.")
        case .missingPlace: return String(localized: "Choose a hotel from the search results.")
        case .checkoutBeforeCheckin: return String(localized: "Check-out must be after check-in.")
        case .invalidCost: return String(localized: "Hotel cost must be zero or greater.")
        }
    }
}

struct HotelDraftInput: Sendable {
    var name: String
    var place: PlaceSnapshot?
    var checkInDate: Date
    var checkOutDate: Date
    var estimatedCostMinorUnits: Int64?
    var notes: String

    func validated() throws -> HotelDraftInput {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw HotelValidationError.emptyName }
        guard place != nil else { throw HotelValidationError.missingPlace }
        guard checkOutDate > checkInDate else { throw HotelValidationError.checkoutBeforeCheckin }
        if let estimatedCostMinorUnits, estimatedCostMinorUnits < 0 { throw HotelValidationError.invalidCost }
        return self
    }
}

struct TripDraftInput: Sendable {
    var title: String
    var destination: PlaceSnapshot?
    var startDate: Date
    var endDate: Date
    var budgetMinorUnits: Int64?
    var currencyCode: String
    var notes: String

    func validated() throws -> TripDraftInput {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TripValidationError.emptyTitle }
        guard destination != nil else { throw TripValidationError.missingDestination }
        guard endDate >= startDate else { throw TripValidationError.endBeforeStart }
        if let budgetMinorUnits, budgetMinorUnits < 0 { throw TripValidationError.invalidBudget }
        return self
    }
}
