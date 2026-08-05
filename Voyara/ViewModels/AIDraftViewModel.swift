import Combine
import Foundation
import SwiftData

/// Owns the review boundary for AI changes. Loading and MapKit resolution are
/// asynchronous, but applying the accepted subset is one SwiftData transaction.
@MainActor
final class AIDraftViewModel: ObservableObject {
    // MARK: - Review state

    // The summary is provider prose shown above the change list.
    // Changes are the normalized, provider-independent operations.
    // Resolved places are keyed by change ID because one draft can contain
    // several suggestions that happen to share the same title.
    @Published private(set) var summary = ""
    @Published private(set) var changes: [DraftChange] = []
    @Published private(set) var resolvedPlaces: [UUID: PlaceSnapshot] = [:]
    @Published private(set) var unresolved: [UUID: String] = [:]
    @Published private(set) var excluded: Set<UUID> = []
    @Published private(set) var isLoading = true
    @Published var errorMessage: String?
    @Published private(set) var isApplying = false

    // MARK: - Dependencies

    // The view model keeps the aggregate reference for the lifetime of the
    // sheet. It does not create a second in-memory copy of the trip.
    let trip: Trip
    let day: ItineraryDay
    let generateFullPlan: Bool
    let services: VoyaraServices

    init(trip: Trip, day: ItineraryDay, generateFullPlan: Bool, services: VoyaraServices) {
        self.trip = trip
        self.day = day
        self.generateFullPlan = generateFullPlan
        self.services = services
    }

    var canApply: Bool {
        // Every non-excluded change must have a resolved place before the UI can
        // offer confirmation; unresolved rows are intentionally fail-closed.
        !changes.isEmpty && unresolved.keys.contains(where: { !excluded.contains($0) }) == false
    }

    var aiProviderLabel: String { services.aiProviderLabel }
    var isBYOKConfigured: Bool { services.byokManager.isConfigured }

    func loadDraft() async {
        // Full generation and single-day optimization share one preview model,
        // which keeps the confirmation UI independent of the provider selected.
        do {
            if generateFullPlan {
                // Include the current itinerary even for a new full plan so a
                // partially populated trip can never receive duplicate places.
                let request = TravelPlanningRequest(
                    destinationName: trip.destinationName,
                    startDate: trip.startDate,
                    endDate: trip.endDate,
                    interests: [],
                    pace: "balanced",
                    budgetMinorUnits: trip.budgetMinorUnits,
                    currencyCode: trip.currencyCode,
                    notes: trip.notes,
                    dayCount: trip.dayCount,
                    existingItems: allTripActivitySnapshots
                )
                let draft = try await services.travelPlanning.generatePlan(request: request)
                // Full-plan suggestions are additions, so they have no target
                // item ID and are safe to skip individually during review.
                summary = draft.summary
                changes = draft.suggestions.map {
                    DraftChange(
                        id: UUID(),
                        kind: .add,
                        targetItemID: nil,
                        dayIndex: $0.dayIndex,
                        suggestion: $0,
                        detail: String(localized: "Suggested for day \($0.dayIndex + 1).")
                    )
                }
            } else {
                // Optimization receives both the selected day and the complete
                // trip snapshot; cross-day uniqueness cannot be inferred locally
                // from the selected day alone.
                let request = DayOptimizationRequest(
                    destinationName: trip.destinationName,
                    dayIndex: day.dayIndex,
                    existingItems: day.sortedItems.map {
                        ExistingActivitySnapshot(
                            id: $0.id,
                            title: $0.title,
                            scheduledMinute: $0.scheduledMinute,
                            category: $0.category,
                            dayIndex: day.dayIndex,
                            placeName: $0.placeName
                        )
                    },
                    notes: day.notes,
                    allTripItems: allTripActivitySnapshots
                )
                let draft = try await services.travelPlanning.optimizeDay(request: request)
                // Optimization responses already contain their operation kind;
                // preserve it so update/move/remove semantics survive preview.
                summary = draft.summary
                changes = draft.changes
            }
            await resolvePlaces()
            // Loading ends only after resolution, ensuring the first rendered
            // Apply state reflects the true canApply value.
            isLoading = false
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    func exclude(changeID: UUID) {
        // Exclusion is reversible in the UI and does not alter the provider
        // draft, making the review state auditable until Apply is pressed.
        excluded.insert(changeID)
    }

    func apply(using context: ModelContext) {
        // Apply all accepted changes atomically. If saving fails, the user keeps
        // the draft and can retry instead of seeing a partially committed plan.
        isApplying = true
        do {
            try context.transaction {
                // Iterate over the original order so a user can reason about
                // the preview and exclusion behavior remains deterministic.
                for change in changes where !excluded.contains(change.id) {
                    switch change.kind {
                    case .add:
                        // Adds need both a suggestion and a resolved place.
                        // Missing data is ignored because canApply normally
                        // prevents this path, while the guard remains defensive.
                        add(suggestion: change.suggestion, place: resolvedPlaces[change.id], to: change.dayIndex, context: context)
                    case .update:
                        // Updates are scoped to an existing UUID. The place is
                        // replaced only after successful MapKit resolution.
                        guard let item = item(withID: change.targetItemID),
                              let suggestion = change.suggestion,
                              let place = resolvedPlaces[change.id] else { continue }
                        update(item, with: suggestion, place: place)
                    case .move:
                        // Moving preserves the existing item ID and only changes
                        // its relationship/order before optional field updates.
                        guard let item = item(withID: change.targetItemID),
                              let targetDay = trip.sortedDays.first(where: { $0.dayIndex == change.dayIndex }) else { continue }
                        let previousDay = item.day
                        if previousDay?.id != targetDay.id {
                            // Remove from the old relationship before appending
                            // to the new one so SwiftData sees one owner.
                            previousDay?.items.removeAll { $0.id == item.id }
                            targetDay.items.append(item)
                            item.day = targetDay
                            previousDay?.normalizeSortIndexes()
                        }
                        if let suggestion = change.suggestion, let place = resolvedPlaces[change.id] {
                            // A move may also carry updated timing/category data;
                            // apply that payload after the relationship change.
                            update(item, with: suggestion, place: place)
                        }
                        targetDay.normalizeSortIndexes()
                    case .remove:
                        // Delete the relationship row and the SwiftData object;
                        // normalization keeps the remaining list contiguous.
                        guard let item = item(withID: change.targetItemID) else { continue }
                        let previousDay = item.day
                        previousDay?.items.removeAll { $0.id == item.id }
                        previousDay?.normalizeSortIndexes()
                        context.delete(item)
                    }
                }
                trip.sortedDays.forEach { $0.normalizeSortIndexes() }
                // One save covers all accepted operations and updated indexes.
                try context.save()
            }
        } catch {
            errorMessage = error.localizedDescription
            isApplying = false
        }
    }

    private func resolvePlaces() async {
        // AI returns search text rather than coordinates. Resolving every
        // suggestion through MapKit is the trust boundary before persistence.
        var resolvedKeys = Set<String>()
        // Keys resolved during this pass catch duplicates introduced by the AI
        // within the same draft, before any item is persisted.
        for change in changes {
            guard let suggestion = change.suggestion else { continue }
            do {
                // Search around the destination rather than accepting a textual
                // provider answer as an authoritative place identity.
                let region = SearchRegion(center: trip.destinationCoordinate, latitudeDelta: 0.6, longitudeDelta: 0.6)
                if let place = try await services.placeSearch.search(query: suggestion.searchQuery, around: region).first {
                    let key = placeDeduplicationKey(place)
                    // Exclude the update target itself, but compare against all
                    // other saved items to block both cross-day and same-day reuse.
                    let existingKeys = Set(
                        trip.days
                            .flatMap(\.items)
                            .filter { $0.id != change.targetItemID }
                            .map { placeDeduplicationKey($0.placeSnapshot()) }
                    )
                    if existingKeys.contains(key) || resolvedKeys.contains(key) {
                        // A duplicate remains unresolved and therefore blocks
                        // Apply unless the user explicitly excludes it.
                        unresolved[change.id] = String(localized: "This place is already used in this trip: \(place.name)")
                    } else {
                        // Store the exact resolved snapshot used later by add or
                        // update, not merely the search query.
                        resolvedPlaces[change.id] = place
                        resolvedKeys.insert(key)
                    }
                } else {
                    // No result means there is no coordinate-safe object to save.
                    unresolved[change.id] = String(localized: "Place not found: \(suggestion.searchQuery)")
                }
            } catch is CancellationError {
                return
            } catch {
                unresolved[change.id] = String(localized: "Place not found: \(suggestion.searchQuery)")
            }
        }
    }

    private var allTripActivitySnapshots: [ExistingActivitySnapshot] {
        // Flatten SwiftData relationships into Sendable request values once per
        // load; the provider never receives model objects.
        trip.sortedDays.flatMap { day in
            // Include dayIndex and placeName so the remote provider can reason
            // about cross-day reuse without receiving SwiftData relationships.
            day.sortedItems.map {
                ExistingActivitySnapshot(
                    id: $0.id,
                    title: $0.title,
                    scheduledMinute: $0.scheduledMinute,
                    category: $0.category,
                    dayIndex: day.dayIndex,
                    placeName: $0.placeName
                )
            }
        }
    }

    private func placeDeduplicationKey(_ place: PlaceSnapshot) -> String {
        // Prefer MapKit's canonical identifier. The normalized name plus rounded
        // coordinates is a stable fallback for mocks and older iOS versions.
        if let mapKitIdentifier = place.mapKitIdentifier, !mapKitIdentifier.isEmpty {
            // Identifier comparison is the strongest signal when MapKit gives
            // us one; case normalization protects provider/mock differences.
            return "mapkit:\(mapKitIdentifier.lowercased())"
        }
        let normalizedName = place.name
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        // Four decimal places are precise enough for attraction identity while
        // tolerating tiny coordinate differences between search responses.
        return "place:\(normalizedName)|\(String(format: "%.4f", place.coordinate.latitude))|\(String(format: "%.4f", place.coordinate.longitude))"
    }

    private func item(withID id: UUID?) -> ItineraryItem? {
        // Search all days because update/move/remove targets are not guaranteed
        // to belong to the currently selected day.
        guard let id else { return nil }
        return trip.days.flatMap(\.items).first { $0.id == id }
    }

    private func add(suggestion: ActivitySuggestion?, place: PlaceSnapshot?, to dayIndex: Int, context: ModelContext) {
        // Only resolved, in-range suggestions can become persistent items.
        guard let suggestion, let place,
              let targetDay = trip.sortedDays.first(where: { $0.dayIndex == dayIndex }) else { return }
        let item = ItineraryItem(
            // The row is created from normalized data, never directly from raw
            // provider JSON.
            title: suggestion.title,
            place: place,
            scheduledMinute: suggestion.scheduledMinute,
            durationMinutes: suggestion.durationMinutes,
            category: suggestion.category,
            estimatedCostMinorUnits: suggestion.estimatedCostMinorUnits,
            transportMode: suggestion.transportMode,
            notes: suggestion.notes,
            sortIndex: targetDay.items.count
        )
        item.day = targetDay
        targetDay.items.append(item)
        // Explicit insertion keeps the new row visible immediately even when
        // SwiftData has not yet refreshed the relationship query.
        context.insert(item)
    }

    private func update(_ item: ItineraryItem, with suggestion: ActivitySuggestion, place: PlaceSnapshot) {
        // Preserve item.id and its day relationship; AI is editing content, not
        // replacing the user's identity or ownership of the row.
        // Keep the local row's identity while replacing provider-generated
        // content with the confirmed, MapKit-resolved snapshot.
        item.title = suggestion.title
        item.placeName = place.name
        item.address = place.address
        item.latitude = place.coordinate.latitude
        item.longitude = place.coordinate.longitude
        item.mapKitIdentifier = place.mapKitIdentifier
        item.scheduledMinute = suggestion.scheduledMinute
        item.durationMinutes = suggestion.durationMinutes
        item.categoryRaw = suggestion.category.rawValue
        item.estimatedCostMinorUnits = suggestion.estimatedCostMinorUnits
        item.transportMode = suggestion.transportMode
        item.notes = suggestion.notes
    }
}
