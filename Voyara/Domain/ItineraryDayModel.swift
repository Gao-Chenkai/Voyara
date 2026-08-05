import Foundation
import SwiftData

/// One local-calendar day in a trip. The relationship owns its activity rows,
/// while `sortedItems` provides a stable presentation order for every screen.
@Model
final class ItineraryDay: Identifiable {
    // dayIndex is the stable local-calendar position; notes and AI allowance
    // belong to the day even when it has no activity rows.
    var id: UUID
    var dayIndex: Int
    var notes: String
    var aiEstimatedAdditionalCostMinorUnits: Int64?
    var aiBudgetNotes: String?
    var trip: Trip?

    @Relationship(deleteRule: .cascade, inverse: \ItineraryItem.day)
    var items: [ItineraryItem] = []

    init(dayIndex: Int, notes: String = "") {
        // Relationship arrays start empty and are filled by Trip or add flows.
        self.id = UUID()
        self.dayIndex = dayIndex
        self.notes = notes
        self.aiEstimatedAdditionalCostMinorUnits = nil
        self.aiBudgetNotes = nil
        self.items = []
    }

    var sortedItems: [ItineraryItem] {
        // Timed activities come first; untimed activities retain their manual
        // order. `sortIndex` is the tie-breaker for equal or missing times.
        items.sorted {
            switch ($0.scheduledMinute, $1.scheduledMinute) {
            case let (left?, right?):
                if left != right { return left < right }
            case (_?, nil): return true
            // Untimed rows follow timed rows so the timeline reads naturally.
            case (nil, _?): return false
            default: break
            }
            return $0.sortIndex < $1.sortIndex
        }
    }

    func normalizeSortIndexes() {
        // Re-number after deletes, moves, and AI changes so later inserts do
        // not inherit gaps or an order that differs from the UI.
        for (index, item) in sortedItems.enumerated() { item.sortIndex = index }
    }
}
