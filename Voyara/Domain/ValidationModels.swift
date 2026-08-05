import Foundation

/// Validation failures are typed so forms can show a localized message while
/// tests can assert the exact rejected invariant.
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

/// Hotel dates use a strict interval: check-out must be later than check-in,
/// because a same-day stay has no allocatable night.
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
    // Form inputs are Sendable value types, allowing validation to remain a
    // pure boundary before a MainActor SwiftData mutation.
    var name: String
    var place: PlaceSnapshot?
    var checkInDate: Date
    var checkOutDate: Date
    var estimatedCostMinorUnits: Int64?
    var notes: String

    func validated() throws -> HotelDraftInput {
        // Validate the draft before constructing a SwiftData object, keeping
        // partially valid rows out of the model context.
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw HotelValidationError.emptyName }
        guard place != nil else { throw HotelValidationError.missingPlace }
        guard checkOutDate > checkInDate else { throw HotelValidationError.checkoutBeforeCheckin }
        if let estimatedCostMinorUnits, estimatedCostMinorUnits < 0 { throw HotelValidationError.invalidCost }
        return self
    }
}

struct TripDraftInput: Sendable {
    // The optional destination encodes the unselected-search state explicitly.
    var title: String
    var destination: PlaceSnapshot?
    var startDate: Date
    var endDate: Date
    var budgetMinorUnits: Int64?
    var currencyCode: String
    var notes: String

    func validated() throws -> TripDraftInput {
        // Destination selection is required even when the user typed a valid
        // name: MapKit resolution also provides coordinates and local timezone.
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TripValidationError.emptyTitle }
        guard destination != nil else { throw TripValidationError.missingDestination }
        guard endDate >= startDate else { throw TripValidationError.endBeforeStart }
        if let budgetMinorUnits, budgetMinorUnits < 0 { throw TripValidationError.invalidBudget }
        return self
    }
}
