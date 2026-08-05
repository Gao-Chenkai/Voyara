import Combine
import Foundation
import SwiftData

/// Coordinates selection and presentation state for a trip detail workspace;
/// persistence operations remain explicit and receive a ModelContext from views.
@MainActor
final class TripDetailViewModel: ObservableObject {
    // Boolean flags describe sheet presentation only; they do not represent
    // persisted workflow state.
    let trip: Trip

    @Published var mode: WorkspaceMode = .itinerary
    @Published var selectedDayIndex = 0
    @Published var selectedItemID: UUID?
    @Published var showingAddActivity = false
    @Published var showingAddHotel = false
    @Published var showingAI = false
    @Published var showingEditTrip = false
    @Published var editingItem: ItineraryItem?
    @Published var deleteConfirmation = false

    init(trip: Trip) {
        self.trip = trip
    }

    var selectedDay: ItineraryDay? {
        // Fall back to the first day if a date edit removed the selected index.
        trip.sortedDays.first { $0.dayIndex == selectedDayIndex } ?? trip.sortedDays.first
    }

    var shouldGenerateFullPlan: Bool {
        // Empty means generate; populated means optimize the currently selected
        // day, keeping the action label aligned with actual context.
        trip.days.allSatisfy { $0.items.isEmpty }
    }

    func selectInitialDay() {
        // Set the initial tab state after SwiftData has populated relationships.
        if let firstDay = trip.sortedDays.first {
            selectedDayIndex = firstDay.dayIndex
        }
    }

    func select(dayIndex: Int) {
        // Reset item selection because an item belongs to its previous day.
        selectedDayIndex = dayIndex
        selectedItemID = nil
    }

    func delete(using context: ModelContext) throws {
        // Trip relationships are cascading, so deleting the aggregate removes
        // its days, activities, and hotels in one save.
        context.delete(trip)
        try context.save()
    }

    func hotelTimelinePlacement(for hotel: HotelStay) -> HotelTimelinePlacement {
        // Convert hotel dates into day-column geometry. Midpoint flags represent
        // check-ins/check-outs that share a day seam with adjacent stays.
        let lastDay = max(0, trip.sortedDays.count - 1)
        let checkInDay = dayIndex(for: hotel.checkInDate)
        let checkOutDay = dayIndex(for: hotel.checkOutDate)
        let sameDay = trip.calendar.isDate(hotel.checkInDate, inSameDayAs: hotel.checkOutDate)
        // Adjacent stays that meet on a day seam need half-column offsets so bars
        // do not visually overlap at the transition.
        let hasPreviousHotelOnCheckInDay = trip.sortedHotels.contains {
            $0.id != hotel.id &&
                $0.checkOutDate <= hotel.checkInDate &&
                trip.calendar.isDate($0.checkOutDate, inSameDayAs: hotel.checkInDate)
        }
        let hasNextHotelOnCheckOutDay = trip.sortedHotels.contains {
            // Compare local calendar days, not absolute timestamps, because a
            // midnight seam may be represented by different UTC instants.
            $0.id != hotel.id &&
                $0.checkInDate >= hotel.checkOutDate &&
                trip.calendar.isDate($0.checkInDate, inSameDayAs: hotel.checkOutDate)
        }

        return HotelTimelinePlacement(
            startDay: min(checkInDay, checkOutDay),
            endDay: max(checkInDay, checkOutDay),
            startsAtMidpoint: hasPreviousHotelOnCheckInDay,
            endsAtMidpoint: sameDay ? !hasPreviousHotelOnCheckInDay : hasNextHotelOnCheckOutDay
        )

        func dayIndex(for date: Date) -> Int {
            let target = trip.calendar.startOfDay(for: date)
            if let exactDay = trip.sortedDays.first(where: {
                trip.calendar.isDate(trip.date(for: $0.dayIndex), inSameDayAs: target)
            }) {
                return exactDay.dayIndex
            }
            return date < trip.date(for: 0) ? 0 : lastDay
        }
    }
}
