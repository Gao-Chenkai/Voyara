import Combine
import Foundation
import SwiftData

/// Mutations for one day list. The view model keeps reorder/delete behavior
/// out of SwiftUI views and normalizes the persisted order after each action.
@MainActor
final class ItineraryListViewModel: ObservableObject {
    // The view model receives a day rather than a fetched array so mutations
    // update the same SwiftData relationships the detail screen observes.
    let day: ItineraryDay

    init(day: ItineraryDay) {
        self.day = day
    }

    func delete(at offsets: IndexSet, using context: ModelContext) {
        // Offsets refer to the same sorted projection rendered by the list.
        let items = day.sortedItems
        for offset in offsets {
            // Delete the model object, not just its array position; positions
            // are presentation data and are reconstructed below.
            context.delete(items[offset])
        }
        day.normalizeSortIndexes()
        try? context.save()
    }

    func move(from source: IndexSet, to destination: Int, using context: ModelContext) {
        // Rebuild the sorted value array first, then persist contiguous indexes
        // so timed and untimed presentation stays deterministic.
        var items = day.sortedItems
        let movedItems = source.sorted().map { items[$0] }
        // Remove in descending order so earlier offsets remain valid.
        for index in source.sorted(by: >) {
            items.remove(at: index)
        }
        items.insert(contentsOf: movedItems, at: min(destination, items.count))
        // Persist the new order as a dense zero-based sequence.
        for (index, item) in items.enumerated() {
            item.sortIndex = index
        }
        try? context.save()
    }
}

/// Adds an activity after a real or mock place search has selected its snapshot.
@MainActor
final class AddActivityViewModel: ObservableObject {
    // Search fields are transient form state; selectedPlace is the only search
    // result retained for creation.
    let day: ItineraryDay
    let trip: Trip

    @Published var query = ""
    @Published private(set) var results: [PlaceSnapshot] = []
    @Published private(set) var isSearching = false
    @Published private(set) var selectedPlace: PlaceSnapshot?
    @Published var title = ""
    @Published var scheduledMinute = 9 * 60
    @Published var hasTime = false
    @Published var category: ActivityCategory = .other
    @Published var transportMode: TransportMode = .walking
    @Published var cost = ""
    @Published var notes = ""

    private let placeSearch: any PlaceSearching

    init(day: ItineraryDay, trip: Trip, placeSearch: any PlaceSearching) {
        self.day = day
        self.trip = trip
        self.placeSearch = placeSearch
    }

    func select(place: PlaceSnapshot) {
        // A place selection supplies the default title while still allowing the
        // user to edit that title before saving.
        selectedPlace = place
        title = place.name
        results = []
    }

    func search() async {
        // Search is destination-scoped to reduce ambiguous results around the
        // trip and to keep MapKit work out of the view body.
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
            results = []
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            let region = SearchRegion(center: trip.destinationCoordinate, latitudeDelta: 0.5, longitudeDelta: 0.5)
            // Results are destination-scoped to reduce false matches for common
            // names such as "Central Park" or "Old Town".
            results = try await placeSearch.search(query: query, around: region)
        } catch is CancellationError {
            return
        } catch {
            results = []
        }
    }

    func add(using context: ModelContext) {
        // The new row is linked on both sides of the relationship before save;
        // this makes the in-memory UI update immediately and persists the same
        // aggregate shape.
        guard let selectedPlace else { return }
        let item = ItineraryItem(
            title: title.isEmpty ? selectedPlace.name : title,
            place: selectedPlace,
            scheduledMinute: hasTime ? scheduledMinute : nil,
            category: category,
            estimatedCostMinorUnits: parsedCost,
            transportMode: transportMode,
            notes: notes,
            sortIndex: day.items.count
        )
        // Set both inverse sides before save so the current list and the next
        // fetch observe the same relationship graph.
        item.day = day
        day.items.append(item)
        context.insert(item)
        day.normalizeSortIndexes()
        try? context.save()
    }

    private var parsedCost: Int64? {
        // Currency parsing is intentionally shared in shape with the other
        // forms: invalid optional input means "unpriced", not zero.
        guard let decimal = Decimal(string: cost.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else {
            return nil
        }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

/// Adds a hotel interval and validates its check-in/check-out relationship.
@MainActor
final class AddHotelViewModel: ObservableObject {
    // Hotels belong to the trip rather than an individual day because one stay
    // can span several day columns.
    let trip: Trip

    @Published var query = ""
    @Published private(set) var results: [PlaceSnapshot] = []
    @Published private(set) var isSearching = false
    @Published private(set) var selectedPlace: PlaceSnapshot?
    @Published var name = ""
    @Published var checkInDate: Date
    @Published var checkOutDate: Date
    @Published var cost = ""
    @Published var notes = ""
    @Published var errorMessage: String?

    private let placeSearch: any PlaceSearching

    init(trip: Trip, placeSearch: any PlaceSearching) {
        self.trip = trip
        self.placeSearch = placeSearch
        checkInDate = trip.startDate
        checkOutDate = trip.calendar.date(byAdding: .day, value: 1, to: trip.startDate) ?? trip.endDate
    }

    func select(place: PlaceSnapshot) {
        // Default the editable name from MapKit while retaining the full place
        // snapshot for coordinates and future display.
        selectedPlace = place
        name = place.name
        results = []
    }

    func search() async {
        // Hotel lookup uses the same destination region as activity lookup so
        // the selected stay is near the planned destination.
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
            results = []
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            let region = SearchRegion(center: trip.destinationCoordinate, latitudeDelta: 0.5, longitudeDelta: 0.5)
            results = try await placeSearch.search(query: query, around: region)
        } catch is CancellationError {
            return
        } catch {
            results = []
        }
    }

    func add(using context: ModelContext) throws {
        // Validate before creating the stay; hotel costs are allocated later by
        // the domain model across its exclusive check-out interval.
        let input = try HotelDraftInput(
            name: name.isEmpty ? (selectedPlace?.name ?? "") : name,
            place: selectedPlace,
            checkInDate: checkInDate,
            checkOutDate: checkOutDate,
            estimatedCostMinorUnits: parsedCost,
            notes: notes
        ).validated()
        guard let place = input.place else { throw HotelValidationError.missingPlace }
        let hotel = HotelStay(
            name: input.name,
            place: place,
            checkInDate: input.checkInDate,
            checkOutDate: input.checkOutDate,
            estimatedCostMinorUnits: input.estimatedCostMinorUnits,
            notes: input.notes,
            colorIndex: trip.hotels.count
        )
        // The trip owns the stay; appending and assigning the inverse keeps the
        // timeline immediately consistent before the context save.
        hotel.trip = trip
        trip.hotels.append(hotel)
        context.insert(hotel)
        try context.save()
    }

    private var parsedCost: Int64? {
        guard let decimal = Decimal(string: cost.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else {
            return nil
        }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

/// Edits user-owned fields while preserving the activity's resolved place.
@MainActor
final class ActivityEditorViewModel: ObservableObject {
    // Copy editable scalar values into @Published state so Cancel leaves the
    // persisted model untouched.
    let item: ItineraryItem

    @Published var title: String
    @Published var hasTime: Bool
    @Published var scheduledMinute: Int
    @Published var duration: Int
    @Published var category: ActivityCategory
    @Published var transportMode: TransportMode
    @Published var cost: String
    @Published var notes: String

    init(item: ItineraryItem) {
        self.item = item
        title = item.title
        hasTime = item.scheduledMinute != nil
        scheduledMinute = item.scheduledMinute ?? 9 * 60
        duration = item.durationMinutes
        category = item.category
        transportMode = item.transportMode
        cost = item.estimatedCostMinorUnits.map { String(format: "%.2f", Double($0) / 100) } ?? ""
        notes = item.notes
        // The default time is a form convenience only; hasTime distinguishes it
        // from a user-selected schedule.
    }

    func save(using context: ModelContext) {
        // Do not replace place coordinates here: editing an activity's title or
        // timing must not silently discard its MapKit resolution.
        item.title = title
        item.scheduledMinute = hasTime ? scheduledMinute : nil
        item.durationMinutes = duration
        item.categoryRaw = category.rawValue
        item.transportMode = transportMode
        item.estimatedCostMinorUnits = parsedCost
        item.notes = notes
        try? context.save()
    }

    private var parsedCost: Int64? {
        guard let decimal = Decimal(string: cost.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else {
            return nil
        }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

/// Handles date edits that may remove trailing itinerary days.
@MainActor
final class EditTripViewModel: ObservableObject {
    // Date changes are held in form state until Save. Pending dates are retained
    // separately when a destructive trim needs user confirmation.
    let trip: Trip

    @Published var title: String
    @Published var startDate: Date
    @Published var endDate: Date
    @Published var budget: String
    @Published var notes: String
    @Published var pendingTrim = false

    private var pendingStart: Date?
    private var pendingEnd: Date?

    init(trip: Trip) {
        self.trip = trip
        title = trip.title
        startDate = trip.startDate
        endDate = trip.endDate
        budget = trip.budgetMinorUnits.map { String(format: "%.2f", Double($0) / 100) } ?? ""
        notes = trip.notes
    }

    func save(using context: ModelContext) -> Bool {
        // Ask for confirmation only when truncation would delete populated days;
        // extending or removing empty days can be applied immediately.
        let newCount = TripDayCount.value(startDate: startDate, endDate: endDate, timeZoneIdentifier: trip.timeZoneIdentifier)
        if newCount < trip.dayCount && trip.sortedDays.dropFirst(newCount).contains(where: { !$0.items.isEmpty }) {
            // Do not delete populated days just because a date picker changed;
            // hand the decision back to the confirmation alert.
            pendingStart = startDate
            pendingEnd = endDate
            pendingTrim = true
            return false
        }
        apply(startDate: startDate, endDate: endDate, using: context)
        return true
    }

    func confirmTrim(using context: ModelContext) {
        // Pending dates are captured separately so the confirmation action uses
        // exactly the values the user reviewed.
        guard let pendingStart, let pendingEnd else { return }
        apply(startDate: pendingStart, endDate: pendingEnd, using: context)
        pendingTrim = false
    }

    private func apply(startDate: Date, endDate: Date, using context: ModelContext) {
        // Delete trailing days first, then synchronize the aggregate to the new
        // count and save once so relationship changes remain coherent.
        let newCount = TripDayCount.value(startDate: startDate, endDate: endDate, timeZoneIdentifier: trip.timeZoneIdentifier)
        for day in trip.sortedDays where day.dayIndex >= newCount {
            // Cascade deletion removes the activities on trimmed days. This is
            // why populated trims are confirmed before reaching this method.
            context.delete(day)
        }
        trip.title = title
        trip.startDate = startDate
        trip.endDate = endDate
        trip.budgetMinorUnits = parsedBudget
        trip.notes = notes
        _ = trip.synchronizeDays()
        // Reinsert surviving/new day rows explicitly for an immediate, stable
        // in-memory relationship after a trim or extension.
        for day in trip.days {
            context.insert(day)
        }
        try? context.save()
    }

    private var parsedBudget: Int64? {
        guard let decimal = Decimal(string: budget.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else {
            return nil
        }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

/// Persists the optional trip-level budget without mixing it into row editing.
@MainActor
final class BudgetSummaryViewModel: ObservableObject {
    let trip: Trip
    @Published var budget: String
    @Published var showingBudgetAI = false

    init(trip: Trip) {
        self.trip = trip
        budget = trip.budgetMinorUnits.map { String(format: "%.2f", Double($0) / 100) } ?? ""
    }

    func saveBudget(using context: ModelContext) {
        // A malformed or negative value clears the optional budget rather than
        // persisting a misleading zero.
        let decimal = Decimal(string: budget.replacingOccurrences(of: ",", with: "."))
        trip.budgetMinorUnits = decimal.flatMap { $0 >= 0 ? NSDecimalNumber(decimal: $0 * 100).int64Value : nil }
        try? context.save()
    }
}

/// Loads an additive AI budget draft and applies only still-unpriced fields.
@MainActor
final class AIBudgetEstimateViewModel: ObservableObject {
    // This model intentionally has no place-resolution stage: estimates target
    // existing UUIDs and are applied only to still-unpriced records.
    let trip: Trip
    let services: VoyaraServices
    @Published private(set) var draft: BudgetEstimateDraft?
    @Published private(set) var isLoading = true
    @Published private(set) var isApplying = false
    @Published var errorMessage: String?

    init(trip: Trip, services: VoyaraServices) {
        self.trip = trip
        self.services = services
    }

    var providerLabel: String { services.aiProviderLabel }
    var isBYOKConfigured: Bool { services.byokManager.isConfigured }

    func loadDraft() async {
        // Loading is read-only; no estimate reaches SwiftData before explicit
        // confirmation in the sheet.
        do {
            draft = try await services.travelPlanning.estimateBudget(request: budgetRequest)
            isLoading = false
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func itemTitle(for id: UUID) -> String {
        trip.days.flatMap(\.items).first(where: { $0.id == id })?.title ?? String(localized: "Activity")
    }

    func hotelName(for id: UUID) -> String {
        trip.hotels.first(where: { $0.id == id })?.name ?? String(localized: "Hotel")
    }

    func apply(using context: ModelContext) {
        // Preserve every user-entered amount. AI may fill nil values and append
        // daily allowances, but it never overwrites an existing cost.
        guard let draft else { return }
        isApplying = true
        for estimate in draft.activityEstimates {
            // Guarding nil is the core trust rule: user-entered prices win over
            // provider suggestions even if the draft is stale.
            if let item = trip.days.flatMap(\.items).first(where: { $0.id == estimate.itemID }), item.estimatedCostMinorUnits == nil {
                item.estimatedCostMinorUnits = estimate.amountMinorUnits
            }
        }
        for estimate in draft.hotelEstimates {
            if let hotel = trip.hotels.first(where: { $0.id == estimate.hotelID }), hotel.estimatedCostMinorUnits == nil {
                hotel.estimatedCostMinorUnits = estimate.amountMinorUnits
            }
        }
        for day in trip.days {
            // Daily estimates replace only the AI allowance for that day; they
            // are not mixed into saved activity costs.
            let estimates = draft.dailyEstimates.filter { $0.dayIndex == day.dayIndex }
            day.aiEstimatedAdditionalCostMinorUnits = estimates.reduce(0) { $0 + $1.amountMinorUnits }
            day.aiBudgetNotes = estimates.map(\.title).joined(separator: " · ")
            if estimates.isEmpty {
                day.aiEstimatedAdditionalCostMinorUnits = nil
                day.aiBudgetNotes = nil
            }
        }
        trip.updatedAt = Date()
        do {
            try context.save()
        } catch {
            errorMessage = error.localizedDescription
            isApplying = false
        }
    }

    private var budgetRequest: BudgetEstimateRequest {
        // Snapshot the aggregate into provider-safe values, including current
        // prices so the provider can distinguish missing from known costs.
        BudgetEstimateRequest(
            destinationName: trip.destinationName,
            currencyCode: trip.currencyCode,
            budgetMinorUnits: trip.budgetMinorUnits,
            days: trip.sortedDays.map { day in
                // Include known activity costs so the provider can distinguish
                // missing prices from intentionally free activities.
                BudgetDaySnapshot(
                    dayIndex: day.dayIndex,
                    dateLabel: trip.date(for: day.dayIndex).formatted(.dateTime.year().month().day()),
                    activities: day.sortedItems.map {
                        BudgetActivitySnapshot(
                            id: $0.id,
                            title: $0.title,
                            category: $0.category,
                            estimatedCostMinorUnits: $0.estimatedCostMinorUnits
                        )
                    }
                )
            },
            hotels: trip.sortedHotels.map {
                BudgetHotelSnapshot(
                    id: $0.id,
                    name: $0.name,
                    nights: $0.nights(using: trip.calendar).count,
                    estimatedCostMinorUnits: $0.estimatedCostMinorUnits
                )
            },
            notes: trip.notes
        )
    }
}
