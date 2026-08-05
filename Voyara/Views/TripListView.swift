import SwiftUI

/// Shared list surface for both navigation styles. The parent owns actions so
/// this view does not know how trips are created or configured.
struct TripListView: View {
    // Callbacks are intentionally closures: the list can be reused in both the
    // split detail shell and the phone navigation stack.
    let trips: [Trip]
    @Binding var selection: UUID?
    let isSplitView: Bool
    let onCreate: () -> Void
    let onSettings: () -> Void

    var body: some View {
        // In split view rows are selectable; on iPhone they become links while
        // reusing the same TripRow presentation.
        List(selection: $selection) {
            Section {
                // The query is already sorted by start date in ContentView; this
                // view only decides how each result is navigated.
                if trips.isEmpty {
                    EmptyTripsView(onCreate: onCreate)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 24, leading: 0, bottom: 24, trailing: 0))
                } else {
                    // The empty state is a row-level presentation choice; the
                    // parent still owns the create action.
                    ForEach(trips) { trip in
                        if isSplitView {
                            TripRow(trip: trip)
                                .tag(trip.id)
                        } else {
                            NavigationLink {
                                TripDetailView(trip: trip)
                            } label: {
                                TripRow(trip: trip)
                            }
                        }
                    }
                }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text(String(localized: "Your trips"))
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Text(trips.count, format: .number)
                        .foregroundStyle(.secondary)
                }
                .textCase(nil)
            }
        }
        .navigationTitle("Voyara")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                // Settings is available even when no trips exist.
                Button(action: onSettings) {
                    Label(String(localized: "Settings"), systemImage: "gearshape")
                }
                .accessibilityIdentifier("settingsButton")
            }
            ToolbarItem(placement: .topBarTrailing) {
                // Creation is the primary action in both empty and populated
                // list states.
                Button(action: onCreate) {
                    Label(String(localized: "New trip"), systemImage: "plus")
                }
                .voyaraProminentButtonStyle()
                .accessibilityIdentifier("newTripButton")
            }
        }
    }
}

/// First-run state that keeps the primary creation action visible in the list.
struct EmptyTripsView: View {
    let onCreate: () -> Void

    var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                // Keep the first-run message compact enough to sit inside a list
                // row while preserving a clear primary action.
            Image(systemName: "map.fill")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(.indigo.gradient)
            Text(String(localized: "Make room for the places ahead."))
                .font(.title2.weight(.bold))
            Text(String(localized: "Plan a calm, flexible itinerary with your places, timing and budget in one view."))
                .foregroundStyle(.secondary)
            Button(action: onCreate) {
                Label(String(localized: "Create your first trip"), systemImage: "plus.circle.fill")
            }
            .voyaraProminentButtonStyle()
            .accessibilityIdentifier("emptyCreateTripButton")
        }
        .padding(24)
        .frame(maxWidth: 440, alignment: .leading)
        .voyaraGlass(cornerRadius: 28, tint: .indigo.opacity(0.12), interactive: true)
    }
}

/// Compact trip summary. Date/status formatting uses the trip's destination
/// calendar rather than the device calendar.
struct TripRow: View {
    let trip: Trip

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.indigo.gradient)
                    .frame(width: 48, height: 48)
                Image(systemName: "airplane")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(trip.title)
                    .font(.headline)
                Text(trip.destinationName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(tripDateLabel(trip))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text(tripStatus(trip))
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusColor(trip))
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tripRow-\(trip.id.uuidString)")
    }

    private func tripDateLabel(_ trip: Trip) -> String {
        // DateFormatter receives the destination calendar/timezone so a trip
        // does not shift dates when viewed by a traveler abroad.
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.calendar = trip.calendar
        formatter.timeZone = trip.calendar.timeZone
        return "\(formatter.string(from: trip.startDate)) – \(formatter.string(from: trip.endDate))"
    }

    private func tripStatus(_ trip: Trip) -> String {
        // Compare start-of-day values so the status is stable throughout a day.
        let today = trip.calendar.startOfDay(for: Date())
        if today < trip.calendar.startOfDay(for: trip.startDate) { return String(localized: "Upcoming") }
        if today > trip.calendar.startOfDay(for: trip.endDate) { return String(localized: "Past") }
        return String(localized: "Now")
    }

    private func statusColor(_ trip: Trip) -> Color {
        switch tripStatus(trip) {
        case String(localized: "Now"): return .green
        case String(localized: "Past"): return .secondary
        default: return .indigo
        }
    }
}
