import Foundation

/// Input shared by the mock and OpenAI-compatible planners. Existing places
/// are context only; no AI result is persisted until MapKit resolves it and
/// the user confirms the draft.
struct TravelPlanningRequest: Codable, Hashable, Sendable {
    // Dates and dayCount describe the requested local-calendar span; the
    // provider must not infer a different number of days from elapsed seconds.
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
        // Suggestions receive stable IDs before preview so a UI row can be
        // excluded independently of the other proposed changes.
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
    // Drafts are immutable preview payloads until a user accepts their changes.
    var id: UUID
    var summary: String
    var suggestions: [ActivitySuggestion]
}

struct DayOptimizationRequest: Codable, Hashable, Sendable {
    // Existing-items is the selected-day view; allTripItems is the global
    // uniqueness context needed for cross-day optimization.
    var destinationName: String
    var dayIndex: Int
    var existingItems: [ExistingActivitySnapshot]
    var notes: String
    /// All trip activities, not just the selected day, for cross-day de-duplication.
    var allTripItems: [ExistingActivitySnapshot] = []
}

struct ExistingActivitySnapshot: Codable, Hashable, Identifiable, Sendable {
    // Snapshots avoid sending SwiftData relationships or MapKit objects across
    // the service boundary and make requests deterministic for tests.
    var id: UUID
    var title: String
    var scheduledMinute: Int?
    var category: ActivityCategory
    var dayIndex: Int = 0
    var placeName: String = ""
}

enum DraftChangeKind: String, Codable, Sendable {
    // Operations are explicit so Apply can preserve IDs for edits and moves.
    case add
    case update
    case move
    case remove
}

struct DraftChange: Codable, Hashable, Identifiable, Sendable {
    // targetItemID is required for update/move/remove and nil for additions.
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
    // Day index is the stable identity; dateLabel is only provider-readable
    // context and is not used to mutate the model.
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
    // The request contains a complete read-only budget snapshot so the provider
    // can estimate only missing costs without querying persistence itself.
    var destinationName: String
    var currencyCode: String
    var budgetMinorUnits: Int64?
    var days: [BudgetDaySnapshot]
    var hotels: [BudgetHotelSnapshot]
    var notes: String
}

struct ActivityBudgetEstimate: Hashable, Identifiable, Sendable {
    // Estimates target existing IDs and are ignored when their target is missing.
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
    // Daily allowances are additive and therefore do not need a persisted row ID
    // beyond the draft identity used by the review list.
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
        // AI estimates are additive suggestions. Existing user-entered costs
        // are filtered before this draft is built and are never overwritten.
        activityEstimates.reduce(0) { $0 + $1.amountMinorUnits }
            + hotelEstimates.reduce(0) { $0 + $1.amountMinorUnits }
            + dailyEstimates.reduce(0) { $0 + $1.amountMinorUnits }
    }
}
