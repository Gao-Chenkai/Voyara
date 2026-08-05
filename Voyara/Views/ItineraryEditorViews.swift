import SwiftData
import SwiftUI

/// Edits activity metadata while preserving the place snapshot selected earlier.
struct ActivityEditorView: View {
    // The editor starts with a snapshot of scalar fields; cancel therefore
    // dismisses without reverting or partially saving the item.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: ActivityEditorViewModel

    init(item: ItineraryItem) {
        _viewModel = StateObject(wrappedValue: ActivityEditorViewModel(item: item))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Activity")) {
                    // Place is displayed as read-only because changing it would
                    // require a new search and a fresh MapKit snapshot.
                    TextField(String(localized: "Name"), text: $viewModel.title)
                    LabeledContent(String(localized: "Place"), value: viewModel.item.placeName)
                    Toggle(String(localized: "Set a start time"), isOn: $viewModel.hasTime)
                    if viewModel.hasTime {
                        // A time is optional; disabling the toggle restores an
                        // untimed activity instead of storing a default time.
                        DatePicker(String(localized: "Starts"), selection: timeBinding, displayedComponents: .hourAndMinute)
                    }
                    Stepper(value: $viewModel.duration, in: 15...720, step: 15) {
                        // Bounds match the provider normalization range.
                        LabeledContent(String(localized: "Duration"), value: "\(viewModel.duration) min")
                    }
                    Picker(String(localized: "Category"), selection: $viewModel.category) {
                        ForEach(ActivityCategory.allCases) { Text($0.title).tag($0) }
                    }
                    Picker(String(localized: "Travel from previous stop"), selection: $viewModel.transportMode) {
                        ForEach(TransportMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.symbolName).tag(mode)
                        }
                    }
                    TextField(String(localized: "Estimated cost"), text: $viewModel.cost)
                        .keyboardType(.decimalPad)
                }
                Section(String(localized: "Notes")) {
                    TextField(String(localized: "Notes"), text: $viewModel.notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(String(localized: "Edit activity"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save")) {
                        viewModel.save(using: modelContext)
                        dismiss()
                    }
                    .voyaraProminentButtonStyle()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var timeBinding: Binding<Date> {
        // Adapt the persisted minute-of-day to the DatePicker's date-shaped API
        // without introducing a timezone-bearing Date into the model.
        Binding {
            // Use today's date only as a DatePicker carrier for a local clock
            // position; the model never persists this carrier date.
            Calendar.current.date(
                bySettingHour: viewModel.scheduledMinute / 60,
                minute: viewModel.scheduledMinute % 60,
                second: 0,
                of: Date()
            ) ?? Date()
        } set: { date in
            // Reconstruct the minute offset after DatePicker changes.
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            viewModel.scheduledMinute = (components.hour ?? 9) * 60 + (components.minute ?? 0)
        }
    }
}

/// Trip metadata form. Date shortening can trigger the view model's explicit
/// populated-day confirmation alert.
struct EditTripView: View {
    // This form edits the aggregate metadata; days are synchronized by the
    // view model after the user confirms any destructive trim.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: EditTripViewModel

    init(trip: Trip) {
        _viewModel = StateObject(wrappedValue: EditTripViewModel(trip: trip))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Destination remains read-only because changing it would
                    // invalidate every saved coordinate and timezone.
                    TextField(String(localized: "Trip name"), text: $viewModel.title)
                    LabeledContent(String(localized: "Destination"), value: viewModel.trip.destinationName)
                    DatePicker(String(localized: "Starts"), selection: $viewModel.startDate, displayedComponents: .date)
                    DatePicker(String(localized: "Ends"), selection: $viewModel.endDate, displayedComponents: .date)
                }
                Section(String(localized: "Budget")) {
                    // Budget is optional and parsed as minor units on save.
                    TextField(String(localized: "Optional amount"), text: $viewModel.budget)
                        .keyboardType(.decimalPad)
                }
                Section(String(localized: "Notes")) {
                    TextField(String(localized: "Notes"), text: $viewModel.notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(String(localized: "Edit trip"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save")) {
                        if viewModel.save(using: modelContext) {
                            dismiss()
                        }
                    }
                    .voyaraProminentButtonStyle()
                }
            }
            .alert(String(localized: "Remove days with plans?"), isPresented: $viewModel.pendingTrim) {
                // The destructive action is explicit because synchronization
                // would cascade-delete activities on removed days.
                Button(String(localized: "Remove and save"), role: .destructive) {
                    viewModel.confirmTrim(using: modelContext)
                    dismiss()
                }
                Button(String(localized: "Keep current dates"), role: .cancel) {}
            } message: {
                Text(String(localized: "Some activities are on days outside the new date range."))
            }
        }
        .presentationDetents([.medium, .large])
    }
}
