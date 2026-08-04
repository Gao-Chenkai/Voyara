import CoreLocation
import MapKit
import SwiftData
import SwiftUI

private extension Int64 {
    func formattedCurrency(code: String) -> String {
        let amount = (Decimal(string: String(self)) ?? 0) / Decimal(100)
        return amount.formatted(.currency(code: code))
    }
}

extension View {
    @ViewBuilder
    func voyaraGlass(cornerRadius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint).interactive(interactive), in: RoundedRectangle(cornerRadius: cornerRadius))
            } else {
                self.glassEffect(.regular.interactive(interactive), in: RoundedRectangle(cornerRadius: cornerRadius))
            }
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.7)
                }
        }
    }

    @ViewBuilder
    func voyaraProminentButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func voyaraGlassButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

struct ContentView: View {
    @Query(sort: [SortDescriptor(\Trip.startDate)]) private var trips: [Trip]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedTripID: UUID?
    @State private var showingCreateTrip = false
    @State private var showingSettings = false

    private var selectedTrip: Trip? {
        guard let selectedTripID else { return nil }
        return trips.first { $0.id == selectedTripID }
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                iPadLayout
            } else {
                iPhoneLayout
            }
        }
        .tint(.indigo)
        .sheet(isPresented: $showingCreateTrip) {
            CreateTripView()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(manager: services.byokManager)
        }
    }

    private var iPadLayout: some View {
        NavigationSplitView {
            TripListView(trips: trips, selection: $selectedTripID, isSplitView: true, onCreate: { showingCreateTrip = true }, onSettings: { showingSettings = true })
        } detail: {
            if let selectedTrip {
                TripDetailView(trip: selectedTrip)
            } else {
                ContentUnavailableView(
                    String(localized: "Choose a trip"),
                    systemImage: "map",
                    description: Text(String(localized: "Your itinerary and map will appear here."))
                )
            }
        }
    }

    private var iPhoneLayout: some View {
        NavigationStack {
            TripListView(trips: trips, selection: .constant(nil), isSplitView: false, onCreate: { showingCreateTrip = true }, onSettings: { showingSettings = true })
        }
    }
}

private struct TripListView: View {
    let trips: [Trip]
    @Binding var selection: UUID?
    let isSplitView: Bool
    let onCreate: () -> Void
    let onSettings: () -> Void

    var body: some View {
        List(selection: $selection) {
            Section {
                if trips.isEmpty {
                    EmptyTripsView(onCreate: onCreate)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 24, leading: 0, bottom: 24, trailing: 0))
                } else {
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
                Button(action: onSettings) {
                    Label(String(localized: "Settings"), systemImage: "gearshape")
                }
                .accessibilityIdentifier("settingsButton")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onCreate) {
                    Label(String(localized: "New trip"), systemImage: "plus")
                }
                .voyaraProminentButtonStyle()
                .accessibilityIdentifier("newTripButton")
            }
        }
    }
}

private struct EmptyTripsView: View {
    let onCreate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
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

private struct TripRow: View {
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
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.calendar = trip.calendar
        formatter.timeZone = trip.calendar.timeZone
        return "\(formatter.string(from: trip.startDate)) – \(formatter.string(from: trip.endDate))"
    }

    private func tripStatus(_ trip: Trip) -> String {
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

private struct CreateTripView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services

    @State private var title = ""
    @State private var destinationQuery = ""
    @State private var selectedPlace: PlaceSnapshot?
    @State private var searchResults: [PlaceSnapshot] = []
    @State private var startDate = Calendar.current.startOfDay(for: Date())
    @State private var endDate = Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.startOfDay(for: Date())) ?? Date()
    @State private var budget = ""
    @State private var currencyCode = "USD"
    @State private var notes = ""
    @State private var errorMessage: String?
    @State private var isSearching = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "Trip name"), text: $title)
                        .accessibilityIdentifier("tripTitleField")
                    TextField(String(localized: "Search destination"), text: $destinationQuery)
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("destinationSearchField")

                    if let selectedPlace {
                        HStack {
                            Image(systemName: "mappin.and.ellipse")
                                .foregroundStyle(.indigo)
                            VStack(alignment: .leading) {
                                Text(selectedPlace.name).font(.headline)
                                Text(selectedPlace.address).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        .padding(.vertical, 4)
                        .voyaraGlass(cornerRadius: 16, tint: .indigo.opacity(0.1), interactive: true)
                    }

                    if isSearching {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        ForEach(searchResults) { place in
                            Button {
                                selectedPlace = place
                                destinationQuery = place.name
                                searchResults = []
                            } label: {
                                HStack {
                                    Image(systemName: "mappin")
                                    VStack(alignment: .leading) {
                                        Text(place.name).foregroundStyle(.primary)
                                        Text(place.address).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text(String(localized: "Where are you going?"))
                } footer: {
                    Text(String(localized: "Choose a result so Voyara can use its coordinate and local time zone."))
                }

                Section(String(localized: "Dates")) {
                    DatePicker(String(localized: "Starts"), selection: $startDate, displayedComponents: .date)
                    DatePicker(String(localized: "Ends"), selection: $endDate, in: startDate..., displayedComponents: .date)
                }

                Section(String(localized: "Budget")) {
                    HStack {
                        TextField(String(localized: "Optional amount"), text: $budget)
                            .keyboardType(.decimalPad)
                        Picker(String(localized: "Currency"), selection: $currencyCode) {
                            ForEach(["USD", "CNY", "EUR", "JPY", "GBP"], id: \.self) { code in
                                Text(code).tag(code)
                            }
                        }
                        .labelsHidden()
                    }
                }

                Section(String(localized: "Notes")) {
                    TextField(String(localized: "What should you remember?"), text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(String(localized: "New trip"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save"), action: save)
                        .voyaraProminentButtonStyle()
                        .accessibilityIdentifier("saveTripButton")
                }
            }
            .alert(String(localized: "Could not save trip"), isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
                Button(String(localized: "OK")) { errorMessage = nil }
            } message: { message in
                Text(message)
            }
        }
        .presentationDetents([.large])
        .task(id: destinationQuery) {
            guard selectedPlace?.name != destinationQuery, destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
                return
            }
            try? await Task.sleep(nanoseconds: 280_000_000)
            await searchPlaces()
        }
    }

    private func searchPlaces() async {
        isSearching = true
        defer { isSearching = false }
        do {
            searchResults = try await services.placeSearch.search(query: destinationQuery, around: nil)
        } catch {
            searchResults = []
        }
    }

    private func save() {
        do {
            let input = try TripDraftInput(
                title: title.isEmpty ? (selectedPlace?.name ?? "") : title,
                destination: selectedPlace,
                startDate: startDate,
                endDate: endDate,
                budgetMinorUnits: parsedBudget,
                currencyCode: currencyCode,
                notes: notes
            ).validated()
            guard let destination = input.destination else { throw TripValidationError.missingDestination }
            let trip = Trip(
                title: input.title,
                destination: destination,
                startDate: input.startDate,
                endDate: input.endDate,
                budgetMinorUnits: input.budgetMinorUnits,
                currencyCode: input.currencyCode,
                notes: input.notes
            )
            modelContext.insert(trip)
            for day in trip.days { modelContext.insert(day) }
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var parsedBudget: Int64? {
        guard let decimal = Decimal(string: budget.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else { return nil }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var manager: BYOKManager

    @State private var baseURL = ""
    @State private var model = ""
    @State private var apiKey = ""
    @State private var isBusy = false
    @State private var message: String?
    @State private var errorMessage: String?

    init(manager: BYOKManager) {
        _manager = ObservedObject(wrappedValue: manager)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: manager.isConfigured ? "checkmark.shield.fill" : "sparkles")
                            .foregroundStyle(manager.isConfigured ? .green : .indigo)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(manager.isConfigured ? String(localized: "BYOK is active") : String(localized: "Demo AI is active"))
                                .font(.headline)
                            Text(manager.isConfigured ? String(localized: "Your key is stored in Keychain.") : String(localized: "The deterministic local Mock provider is used until you connect a key."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 5)
                } header: {
                    Text(String(localized: "AI provider"))
                }

                Section {
                    TextField(String(localized: "Base URL"), text: $baseURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("byokBaseURLField")
                    TextField(String(localized: "Model"), text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("byokModelField")
                    SecureField(manager.isConfigured ? String(localized: "Replace API key (optional)") : String(localized: "API key"), text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("byokAPIKeyField")
                    Button(String(localized: "Save and activate"), action: save)
                        .voyaraProminentButtonStyle()
                        .disabled(isBusy)
                        .accessibilityIdentifier("saveBYOKButton")
                } header: {
                    Text(String(localized: "OpenAI-compatible connection"))
                } footer: {
                    Text(String(localized: "Use a provider base URL such as https://api.openai.com/v1. HTTP is accepted only for localhost providers."))
                }

                Section {
                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Label(String(localized: "Test connection"), systemImage: "bolt.horizontal.circle")
                            Spacer()
                            if isBusy { ProgressView() }
                        }
                    }
                    .disabled(!manager.isConfigured || isBusy)
                    if manager.isConfigured {
                        Button(String(localized: "Disconnect BYOK"), role: .destructive, action: disconnect)
                    }
                }

                Section {
                    Label(String(localized: "API keys never leave this device except in the Authorization header sent to your configured provider."), systemImage: "lock.shield")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Label(String(localized: "When BYOK is active, trip details are sent to that provider to generate a draft. Nothing is written to the itinerary until you confirm the preview."), systemImage: "arrow.up.right.square")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(String(localized: "Privacy"))
                }

                if let message {
                    Section { Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                }
            }
            .navigationTitle(String(localized: "Settings"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                }
            }
            .alert(String(localized: "BYOK settings"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(String(localized: "OK")) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .presentationDetents([.large])
        .task {
            baseURL = manager.settings.baseURL
            model = manager.settings.model
        }
    }

    private func save() {
        do {
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (manager.apiKey ?? "")
                : apiKey
            try manager.save(baseURL: baseURL, model: model, apiKey: key)
            apiKey = ""
            message = String(localized: "BYOK is active. New AI drafts will use this provider.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func disconnect() {
        do {
            try manager.disconnect()
            apiKey = ""
            message = String(localized: "BYOK disconnected. Voyara will use the local demo provider.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func testConnection() async {
        guard let service = manager.makeService() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await service.testConnection()
            message = String(localized: "Connection succeeded.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private enum WorkspaceMode: String, CaseIterable, Identifiable {
    case itinerary
    case map
    case budget

    var id: String { rawValue }

    var title: String {
        switch self {
        case .itinerary: return String(localized: "Itinerary")
        case .map: return String(localized: "Map")
        case .budget: return String(localized: "Budget")
        }
    }
}

private struct TripDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    @Environment(\.dismiss) private var dismiss
    let trip: Trip

    @State private var mode: WorkspaceMode = .itinerary
    @State private var selectedDayIndex = 0
    @State private var selectedItemID: UUID?
    @State private var showingAddActivity = false
    @State private var showingAddHotel = false
    @State private var showingAI = false
    @State private var showingEditTrip = false
    @State private var editingItem: ItineraryItem?
    @State private var deleteConfirmation = false

    private var selectedDay: ItineraryDay? {
        trip.sortedDays.first { $0.dayIndex == selectedDayIndex } ?? trip.sortedDays.first
    }

    var body: some View {
        VStack(spacing: 0) {
            tripHeader
            hotelTimeline
            dayPicker
            Picker(String(localized: "View"), selection: $mode) {
                ForEach(WorkspaceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 10)

            Group {
                switch mode {
                case .itinerary:
                    if let selectedDay {
                        ItineraryListView(day: selectedDay, selectedItemID: $selectedItemID, onEdit: { editingItem = $0 })
                    }
                case .map:
                    if let selectedDay {
                        ItineraryMapView(trip: trip, day: selectedDay, selectedItemID: $selectedItemID)
                    }
                case .budget:
                    BudgetSummaryView(trip: trip)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(trip.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showingAddActivity = true
                    } label: {
                        Label(String(localized: "Add place"), systemImage: "mappin.and.ellipse")
                    }
                    Button {
                        showingAddHotel = true
                    } label: {
                        Label(String(localized: "Add hotel"), systemImage: "bed.double.fill")
                    }
                    Button {
                        showingAI = true
                    } label: {
                        Label(
                            trip.days.allSatisfy { $0.items.isEmpty } ? String(localized: "Generate with AI") : String(localized: "Optimize this day"),
                            systemImage: "sparkles"
                        )
                    }
                    Divider()
                    Button {
                        showingEditTrip = true
                    } label: {
                        Label(String(localized: "Edit trip"), systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        deleteConfirmation = true
                    } label: {
                        Label(String(localized: "Delete trip"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityIdentifier("tripActionsButton")
            }
        }
        .onAppear {
            selectedDayIndex = trip.sortedDays.first?.dayIndex ?? 0
        }
        .sheet(isPresented: $showingAddActivity) {
            if let selectedDay { AddActivityView(day: selectedDay, trip: trip) }
        }
        .sheet(isPresented: $showingAddHotel) {
            AddHotelView(trip: trip)
        }
        .sheet(isPresented: $showingAI) {
            if let selectedDay { AIDraftSheet(trip: trip, day: selectedDay, generateFullPlan: trip.days.allSatisfy { $0.items.isEmpty }) }
        }
        .sheet(item: $editingItem) { item in
            ActivityEditorView(item: item)
        }
        .sheet(isPresented: $showingEditTrip) {
            EditTripView(trip: trip)
        }
        .alert(String(localized: "Delete this trip?"), isPresented: $deleteConfirmation) {
            Button(String(localized: "Delete"), role: .destructive) {
                modelContext.delete(trip)
                try? modelContext.save()
                dismiss()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes the itinerary and budget from this device."))
        }
    }

    private var tripHeader: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(trip.destinationName)
                    .font(.title2.weight(.bold))
                Text(trip.destinationAddress)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(String(trip.dayCount))
                    .font(.title2.weight(.bold).monospacedDigit())
                Text(trip.dayCount == 1 ? String(localized: "day") : String(localized: "days"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var dayPicker: some View {
        GeometryReader { proxy in
            let metrics = DayTimelineMetrics(containerWidth: proxy.size.width, dayCount: trip.sortedDays.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: metrics.spacing) {
                    ForEach(trip.sortedDays) { day in
                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                selectedDayIndex = day.dayIndex
                                selectedItemID = nil
                            }
                        } label: {
                            VStack(spacing: 3) {
                                Text("D\(day.dayIndex + 1)")
                                    .font(.caption.weight(.bold))
                                Text(trip.date(for: day.dayIndex), format: .dateTime.month(.abbreviated).day())
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .foregroundStyle(day.dayIndex == selectedDayIndex ? .white : .primary)
                            .background(day.dayIndex == selectedDayIndex ? Color.indigo : .clear, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .frame(width: metrics.columnWidth, height: 60)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dayChip-\(day.dayIndex)")
                    }
                }
                .frame(width: metrics.contentWidth, alignment: .leading)
            }
        }
        .frame(height: 60)
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    private var hotelTimeline: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(String(localized: "Hotels"), systemImage: "bed.double.fill")
                    .font(.headline)
                Spacer()
                Button {
                    showingAddHotel = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Add hotel"))
            }

            if trip.sortedHotels.isEmpty {
                Button {
                    showingAddHotel = true
                } label: {
                    Label(String(localized: "Add a hotel to anchor your stay"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 15)
                .padding(.vertical, 13)
                .voyaraGlass(cornerRadius: 18, tint: .indigo.opacity(0.09), interactive: true)
            } else {
                GeometryReader { proxy in
                    let metrics = DayTimelineMetrics(containerWidth: proxy.size.width, dayCount: trip.sortedDays.count)
                    ScrollView(.horizontal, showsIndicators: false) {
                        ZStack(alignment: .leading) {
                            ForEach(trip.sortedHotels) { hotel in
                                let placement = hotelTimelinePlacement(for: hotel)
                                let width = metrics.width(for: placement)
                                HotelTimelineBar(hotel: hotel)
                                    .frame(width: width, height: 68)
                                    .position(
                                        x: metrics.startOffset(for: placement) + width / 2,
                                        y: 34
                                    )
                            }
                        }
                        .frame(width: metrics.contentWidth, height: 68, alignment: .leading)
                    }
                }
                .frame(height: 68)
            }
        }
        .padding(.horizontal)
        .padding(.top, 6)
        .padding(.bottom, 5)
    }

    private func hotelTimelinePlacement(for hotel: HotelStay) -> HotelTimelinePlacement {
        let lastDay = max(0, trip.sortedDays.count - 1)
        let checkInDay = dayIndex(for: hotel.checkInDate)
        let checkOutDay = dayIndex(for: hotel.checkOutDate)
        let sameDay = trip.calendar.isDate(hotel.checkInDate, inSameDayAs: hotel.checkOutDate)
        let hasPreviousHotelOnCheckInDay = trip.sortedHotels.contains {
            $0.id != hotel.id && $0.checkOutDate <= hotel.checkInDate
                && trip.calendar.isDate($0.checkOutDate, inSameDayAs: hotel.checkInDate)
        }
        let hasNextHotelOnCheckOutDay = trip.sortedHotels.contains {
            $0.id != hotel.id && $0.checkInDate >= hotel.checkOutDate
                && trip.calendar.isDate($0.checkInDate, inSameDayAs: hotel.checkOutDate)
        }

        return HotelTimelinePlacement(
            startDay: min(checkInDay, checkOutDay),
            endDay: max(checkInDay, checkOutDay),
            startsAtMidpoint: hasPreviousHotelOnCheckInDay,
            endsAtMidpoint: sameDay ? !hasPreviousHotelOnCheckInDay : hasNextHotelOnCheckOutDay
        )

        func dayIndex(for date: Date) -> Int {
            let target = trip.calendar.startOfDay(for: date)
            if let exactDay = trip.sortedDays.first(where: { trip.calendar.isDate(trip.date(for: $0.dayIndex), inSameDayAs: target) }) {
                return exactDay.dayIndex
            }
            return date < trip.date(for: 0) ? 0 : lastDay
        }
    }
}

private struct HotelTimelinePlacement {
    let startDay: Int
    let endDay: Int
    let startsAtMidpoint: Bool
    let endsAtMidpoint: Bool
}

private struct DayTimelineMetrics {
    let dayCount: Int
    let columnWidth: CGFloat
    let spacing: CGFloat = 10
    private let seamInset: CGFloat = 2

    init(containerWidth: CGFloat, dayCount: Int) {
        self.dayCount = max(1, dayCount)
        let availableWidth = max(0, containerWidth - CGFloat(self.dayCount - 1) * spacing)
        columnWidth = max(68, availableWidth / CGFloat(self.dayCount))
    }

    var contentWidth: CGFloat {
        CGFloat(dayCount) * columnWidth + CGFloat(dayCount - 1) * spacing
    }

    func startOffset(for placement: HotelTimelinePlacement) -> CGFloat {
        columnStart(for: placement.startDay)
            + (placement.startsAtMidpoint ? columnWidth / 2 + seamInset : 0)
    }

    func width(for placement: HotelTimelinePlacement) -> CGFloat {
        let startDay = min(max(0, placement.startDay), dayCount - 1)
        let endDay = min(max(startDay, placement.endDay), dayCount - 1)
        let start = columnStart(for: startDay)
            + (placement.startsAtMidpoint ? columnWidth / 2 + seamInset : 0)
        let end = columnStart(for: endDay) + columnWidth
            - (placement.endsAtMidpoint ? columnWidth / 2 + seamInset : 0)
        return max(1, end - start)
    }

    private func columnStart(for dayIndex: Int) -> CGFloat {
        CGFloat(min(max(0, dayIndex), dayCount - 1)) * (columnWidth + spacing)
    }
}

private struct HotelTimelineBar: View {
    let hotel: HotelStay

    private var tint: Color {
        [.indigo, .teal, .orange, .pink, .green][hotel.colorIndex % 5]
    }

    var body: some View {
        Text(hotel.name)
            .font(.subheadline.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .allowsTightening(true)
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(.white.opacity(0.35), lineWidth: 0.8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(hotel.name)
    }
}

private struct ItineraryListView: View {
    @Environment(\.modelContext) private var modelContext
    let day: ItineraryDay
    @Binding var selectedItemID: UUID?
    let onEdit: (ItineraryItem) -> Void

    var body: some View {
        List {
            if day.sortedItems.isEmpty {
                ContentUnavailableView(
                    String(localized: "No plans yet"),
                    systemImage: "calendar.badge.plus",
                    description: Text(String(localized: "Add a place or ask Voyara to draft this trip."))
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(day.sortedItems) { item in
                    ActivityRow(item: item, isSelected: selectedItemID == item.id)
                        .contentShape(Rectangle())
                        .onTapGesture { selectedItemID = item.id; onEdit(item) }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("activityRow-\(item.id.uuidString)")
                }
                .onDelete(perform: delete)
                .onMove(perform: move)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        let items = day.sortedItems
        for offset in offsets { modelContext.delete(items[offset]) }
        day.normalizeSortIndexes()
        try? modelContext.save()
    }

    private func move(from source: IndexSet, to destination: Int) {
        var items = day.sortedItems
        items.move(fromOffsets: source, toOffset: destination)
        for (index, item) in items.enumerated() { item.sortIndex = index }
        try? modelContext.save()
    }
}

private struct ActivityRow: View {
    let item: ItineraryItem
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: item.category.symbolName)
                .font(.headline)
                .foregroundStyle(isSelected ? .white : .indigo)
                .frame(width: 38, height: 38)
                .background(isSelected ? Color.indigo : Color.indigo.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title)
                        .font(.headline)
                    Spacer()
                    if let timeLabel = item.timeLabel {
                        Text(timeLabel)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Text(item.placeName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 12) {
                    Label(item.category.title, systemImage: item.category.symbolName)
                    Label("\(item.durationMinutes) min", systemImage: "clock")
                    if let cost = item.estimatedCostMinorUnits {
                        Text(cost.formattedCurrency(code: item.day?.trip?.currencyCode ?? "USD"))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(15)
        .voyaraGlass(cornerRadius: 22, tint: isSelected ? .indigo.opacity(0.18) : nil, interactive: true)
        .padding(.vertical, 4)
    }
}

private struct AddActivityView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    let day: ItineraryDay
    let trip: Trip

    @State private var query = ""
    @State private var results: [PlaceSnapshot] = []
    @State private var isSearching = false
    @State private var selectedPlace: PlaceSnapshot?
    @State private var title = ""
    @State private var scheduledMinute = 9 * 60
    @State private var hasTime = false
    @State private var category: ActivityCategory = .other
    @State private var transportMode: TransportMode = .walking
    @State private var cost = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Find a place")) {
                    TextField(String(localized: "Search this destination"), text: $query)
                        .accessibilityIdentifier("activitySearchField")
                    if isSearching { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(results) { place in
                        Button {
                            selectedPlace = place
                            title = place.name
                            results = []
                        } label: {
                            HStack {
                                Image(systemName: "mappin.circle.fill").foregroundStyle(.indigo)
                                VStack(alignment: .leading) {
                                    Text(place.name).foregroundStyle(.primary)
                                    Text(place.address).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if let selectedPlace {
                        Label(selectedPlace.name, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                if selectedPlace != nil {
                    Section(String(localized: "Details")) {
                        TextField(String(localized: "Activity name"), text: $title)
                        Toggle(String(localized: "Set a start time"), isOn: $hasTime)
                        if hasTime {
                            DatePicker(String(localized: "Starts"), selection: timeBinding, displayedComponents: .hourAndMinute)
                        }
                        Picker(String(localized: "Category"), selection: $category) {
                            ForEach(ActivityCategory.allCases) { Text($0.title).tag($0) }
                        }
                        Picker(String(localized: "Travel from previous stop"), selection: $transportMode) {
                            ForEach(TransportMode.allCases) { mode in
                                Label(mode.title, systemImage: mode.symbolName).tag(mode)
                            }
                        }
                        TextField(String(localized: "Estimated cost"), text: $cost)
                            .keyboardType(.decimalPad)
                        TextField(String(localized: "Notes"), text: $notes, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }
            }
            .navigationTitle(String(localized: "Add place"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Add"), action: add)
                        .voyaraProminentButtonStyle()
                        .disabled(selectedPlace == nil)
                        .accessibilityIdentifier("confirmAddActivityButton")
                }
            }
        }
        .presentationDetents([.large])
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            await search()
        }
    }

    private var timeBinding: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: scheduledMinute / 60, minute: scheduledMinute % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            scheduledMinute = (components.hour ?? 9) * 60 + (components.minute ?? 0)
        }
    }

    private func search() async {
        isSearching = true
        defer { isSearching = false }
        do {
            let region = SearchRegion(center: trip.destinationCoordinate, latitudeDelta: 0.5, longitudeDelta: 0.5)
            results = try await services.placeSearch.search(query: query, around: region)
        } catch { results = [] }
    }

    private func add() {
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
        item.day = day
        day.items.append(item)
        modelContext.insert(item)
        day.normalizeSortIndexes()
        try? modelContext.save()
        dismiss()
    }

    private var parsedCost: Int64? {
        guard let decimal = Decimal(string: cost.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else { return nil }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

private struct AddHotelView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    let trip: Trip

    @State private var query = ""
    @State private var results: [PlaceSnapshot] = []
    @State private var isSearching = false
    @State private var selectedPlace: PlaceSnapshot?
    @State private var name = ""
    @State private var checkInDate: Date
    @State private var checkOutDate: Date
    @State private var cost = ""
    @State private var notes = ""
    @State private var errorMessage: String?

    init(trip: Trip) {
        self.trip = trip
        _checkInDate = State(initialValue: trip.startDate)
        _checkOutDate = State(initialValue: trip.calendar.date(byAdding: .day, value: 1, to: trip.startDate) ?? trip.endDate)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Find a hotel")) {
                    TextField(String(localized: "Search hotels in this destination"), text: $query)
                        .accessibilityIdentifier("hotelSearchField")
                    if isSearching { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(results) { place in
                        Button {
                            selectedPlace = place
                            name = place.name
                            results = []
                        } label: {
                            HStack {
                                Image(systemName: "bed.double.fill").foregroundStyle(.indigo)
                                VStack(alignment: .leading) {
                                    Text(place.name).foregroundStyle(.primary)
                                    Text(place.address).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if let selectedPlace {
                        Label(selectedPlace.name, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                Section(String(localized: "Stay dates")) {
                    DatePicker(String(localized: "Check-in"), selection: $checkInDate, displayedComponents: .date)
                    DatePicker(String(localized: "Check-out"), selection: $checkOutDate, in: checkInDate..., displayedComponents: .date)
                }

                Section(String(localized: "Details")) {
                    TextField(String(localized: "Hotel name"), text: $name)
                    HStack {
                        TextField(String(localized: "Total stay cost"), text: $cost)
                            .keyboardType(.decimalPad)
                        Text(trip.currencyCode).foregroundStyle(.secondary)
                    }
                    TextField(String(localized: "Notes"), text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(String(localized: "Add hotel"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save"), action: add)
                        .voyaraProminentButtonStyle()
                        .disabled(selectedPlace == nil)
                        .accessibilityIdentifier("saveHotelButton")
                }
            }
            .alert(String(localized: "Could not save hotel"), isPresented: .constant(errorMessage != nil), presenting: errorMessage) { _ in
                Button(String(localized: "OK")) { errorMessage = nil }
            } message: { message in
                Text(message)
            }
        }
        .presentationDetents([.large])
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            await search()
        }
    }

    private func search() async {
        isSearching = true
        defer { isSearching = false }
        do {
            let region = SearchRegion(center: trip.destinationCoordinate, latitudeDelta: 0.5, longitudeDelta: 0.5)
            results = try await services.placeSearch.search(query: query, around: region)
        } catch {
            results = []
        }
    }

    private func add() {
        do {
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
            hotel.trip = trip
            trip.hotels.append(hotel)
            modelContext.insert(hotel)
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var parsedCost: Int64? {
        guard let decimal = Decimal(string: cost.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else { return nil }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

private struct ActivityEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let item: ItineraryItem

    @State private var title: String
    @State private var hasTime: Bool
    @State private var scheduledMinute: Int
    @State private var duration: Int
    @State private var category: ActivityCategory
    @State private var transportMode: TransportMode
    @State private var cost: String
    @State private var notes: String

    init(item: ItineraryItem) {
        self.item = item
        _title = State(initialValue: item.title)
        _hasTime = State(initialValue: item.scheduledMinute != nil)
        _scheduledMinute = State(initialValue: item.scheduledMinute ?? 9 * 60)
        _duration = State(initialValue: item.durationMinutes)
        _category = State(initialValue: item.category)
        _transportMode = State(initialValue: item.transportMode)
        _cost = State(initialValue: item.estimatedCostMinorUnits.map { String(format: "%.2f", Double($0) / 100) } ?? "")
        _notes = State(initialValue: item.notes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Activity")) {
                    TextField(String(localized: "Name"), text: $title)
                    LabeledContent(String(localized: "Place"), value: item.placeName)
                    Toggle(String(localized: "Set a start time"), isOn: $hasTime)
                    if hasTime { DatePicker(String(localized: "Starts"), selection: timeBinding, displayedComponents: .hourAndMinute) }
                    Stepper(value: $duration, in: 15...720, step: 15) {
                        LabeledContent(String(localized: "Duration"), value: "\(duration) min")
                    }
                    Picker(String(localized: "Category"), selection: $category) {
                        ForEach(ActivityCategory.allCases) { Text($0.title).tag($0) }
                    }
                    Picker(String(localized: "Travel from previous stop"), selection: $transportMode) {
                        ForEach(TransportMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.symbolName).tag(mode)
                        }
                    }
                    TextField(String(localized: "Estimated cost"), text: $cost)
                        .keyboardType(.decimalPad)
                }
                Section(String(localized: "Notes")) {
                    TextField(String(localized: "Notes"), text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(String(localized: "Edit activity"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save"), action: save)
                        .voyaraProminentButtonStyle()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var timeBinding: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: scheduledMinute / 60, minute: scheduledMinute % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            scheduledMinute = (components.hour ?? 9) * 60 + (components.minute ?? 0)
        }
    }

    private func save() {
        item.title = title
        item.scheduledMinute = hasTime ? scheduledMinute : nil
        item.durationMinutes = duration
        item.categoryRaw = category.rawValue
        item.transportMode = transportMode
        item.estimatedCostMinorUnits = parsedCost
        item.notes = notes
        try? modelContext.save()
        dismiss()
    }

    private var parsedCost: Int64? {
        guard let decimal = Decimal(string: cost.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else { return nil }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

private struct EditTripView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let trip: Trip

    @State private var title: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var budget: String
    @State private var notes: String
    @State private var pendingTrim = false
    @State private var pendingStart: Date?
    @State private var pendingEnd: Date?

    init(trip: Trip) {
        self.trip = trip
        _title = State(initialValue: trip.title)
        _startDate = State(initialValue: trip.startDate)
        _endDate = State(initialValue: trip.endDate)
        _budget = State(initialValue: trip.budgetMinorUnits.map { String(format: "%.2f", Double($0) / 100) } ?? "")
        _notes = State(initialValue: trip.notes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "Trip name"), text: $title)
                    LabeledContent(String(localized: "Destination"), value: trip.destinationName)
                    DatePicker(String(localized: "Starts"), selection: $startDate, displayedComponents: .date)
                    DatePicker(String(localized: "Ends"), selection: $endDate, in: startDate..., displayedComponents: .date)
                }
                Section(String(localized: "Budget")) {
                    TextField(String(localized: "Optional amount"), text: $budget)
                        .keyboardType(.decimalPad)
                }
                Section(String(localized: "Notes")) {
                    TextField(String(localized: "Notes"), text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(String(localized: "Edit trip"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(String(localized: "Save"), action: save).voyaraProminentButtonStyle() }
            }
            .alert(String(localized: "Remove days with plans?"), isPresented: $pendingTrim) {
                Button(String(localized: "Remove and save"), role: .destructive) {
                    if let pendingStart, let pendingEnd { apply(startDate: pendingStart, endDate: pendingEnd) }
                }
                Button(String(localized: "Keep current dates"), role: .cancel) {}
            } message: {
                Text(String(localized: "Some activities are on days outside the new date range."))
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let oldCount = trip.dayCount
        let newCount = TripDayCount.value(startDate: startDate, endDate: endDate, timeZoneIdentifier: trip.timeZoneIdentifier)
        if newCount < oldCount && trip.sortedDays.dropFirst(newCount).contains(where: { !$0.items.isEmpty }) {
            pendingStart = startDate
            pendingEnd = endDate
            pendingTrim = true
        } else {
            apply(startDate: startDate, endDate: endDate)
        }
    }

    private func apply(startDate: Date, endDate: Date) {
        let newCount = TripDayCount.value(startDate: startDate, endDate: endDate, timeZoneIdentifier: trip.timeZoneIdentifier)
        for day in trip.sortedDays where day.dayIndex >= newCount {
            modelContext.delete(day)
        }
        trip.title = title
        trip.startDate = startDate
        trip.endDate = endDate
        trip.budgetMinorUnits = parsedBudget
        trip.notes = notes
        _ = trip.synchronizeDays()
        for day in trip.days { modelContext.insert(day) }
        try? modelContext.save()
        dismiss()
    }

    private var parsedBudget: Int64? {
        guard let decimal = Decimal(string: budget.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else { return nil }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

private enum TripDayCount {
    static func value(startDate: Date, endDate: Date, timeZoneIdentifier: String) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        return max(1, (calendar.dateComponents([.day], from: calendar.startOfDay(for: startDate), to: calendar.startOfDay(for: endDate)).day ?? 0) + 1)
    }
}

private struct BudgetSummaryView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var showingBudgetAI = false
    let trip: Trip
    @State private var budget: String

    init(trip: Trip) {
        self.trip = trip
        _budget = State(initialValue: trip.budgetMinorUnits.map { String(format: "%.2f", Double($0) / 100) } ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(String(localized: "Estimated spend"))
                            .font(.headline)
                        Spacer()
                        Button {
                            showingBudgetAI = true
                        } label: {
                            Label(String(localized: "Estimate with AI"), systemImage: "sparkles")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("estimateBudgetWithAIButton")
                    }
                    Text(trip.totalEstimatedCostMinorUnits().formattedCurrency(code: trip.currencyCode))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                    if let budgetMinorUnits = trip.budgetMinorUnits {
                        ProgressView(value: min(1, Double(trip.totalEstimatedCostMinorUnits()) / max(1, Double(budgetMinorUnits))))
                            .tint(.indigo)
                        Text("\(trip.totalEstimatedCostMinorUnits().formattedCurrency(code: trip.currencyCode)) / \(budgetMinorUnits.formattedCurrency(code: trip.currencyCode))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(String(localized: "Set a trip budget below to see your pace."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .voyaraGlass(cornerRadius: 26, tint: .indigo.opacity(0.14), interactive: true)

                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "By day"))
                        .font(.headline)
                    ForEach(trip.sortedDays) { day in
                        HStack {
                            Text("D\(day.dayIndex + 1)")
                                .font(.subheadline.weight(.semibold))
                            Text(trip.date(for: day.dayIndex), format: .dateTime.month(.abbreviated).day())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(trip.estimatedCost(for: day).formattedCurrency(code: trip.currencyCode))
                                .font(.subheadline.monospacedDigit())
                        }
                        .padding(.vertical, 7)
                        if let aiCost = day.aiEstimatedAdditionalCostMinorUnits {
                            HStack(spacing: 4) {
                                Text(String(localized: "Includes AI allowance"))
                                Text(aiCost.formattedCurrency(code: trip.currencyCode))
                            }
                            .font(.caption)
                            .foregroundStyle(.indigo)
                            .padding(.leading, 35)
                        }
                    }
                }
                .padding(20)
                .voyaraGlass(cornerRadius: 26, interactive: true)

                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "Trip budget"))
                        .font(.headline)
                    HStack {
                        TextField(String(localized: "Optional amount"), text: $budget)
                            .keyboardType(.decimalPad)
                        Text(trip.currencyCode).foregroundStyle(.secondary)
                    }
                    Button(String(localized: "Save budget")) {
                        trip.budgetMinorUnits = parsedBudget
                        try? modelContext.save()
                    }
                    .voyaraProminentButtonStyle()
                }
                .padding(20)
                .voyaraGlass(cornerRadius: 26, tint: .orange.opacity(0.12), interactive: true)
            }
            .padding()
        }
        .sheet(isPresented: $showingBudgetAI) {
            AIBudgetEstimateSheet(trip: trip)
        }
    }

    private var parsedBudget: Int64? {
        guard let decimal = Decimal(string: budget.replacingOccurrences(of: ",", with: ".")), decimal >= 0 else { return nil }
        return NSDecimalNumber(decimal: decimal * 100).int64Value
    }
}

private struct AIBudgetEstimateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    let trip: Trip

    @State private var draft: BudgetEstimateDraft?
    @State private var isLoading = true
    @State private var isApplying = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 14) {
                        ProgressView()
                        Text(String(localized: "Calculating a budget draft…"))
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMessage {
                    ContentUnavailableView(String(localized: "AI budget unavailable"), systemImage: "chart.pie", description: Text(errorMessage))
                } else if let draft {
                    draftContent(draft)
                }
            }
            .navigationTitle(String(localized: "AI budget estimate"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Apply estimate"), action: apply)
                        .voyaraProminentButtonStyle()
                        .disabled(isApplying || draft == nil)
                        .accessibilityIdentifier("applyAIBudgetButton")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await loadDraft() }
    }

    @ViewBuilder
    private func draftContent(_ draft: BudgetEstimateDraft) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Label(String(localized: "Review before saving"), systemImage: "checkmark.shield")
                        .font(.headline)
                    Text(draft.summary)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Text(String(localized: "New estimated amount"))
                        Text(draft.estimatedAdditionalCostMinorUnits.formattedCurrency(code: trip.currencyCode))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)
                    Label(services.aiProviderLabel, systemImage: services.byokManager.isConfigured ? "key.fill" : "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.indigo)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .voyaraGlass(cornerRadius: 24, tint: .indigo.opacity(0.15), interactive: true)

                if !draft.activityEstimates.isEmpty {
                    Text(String(localized: "Unpriced activities"))
                        .font(.headline)
                    ForEach(draft.activityEstimates) { estimate in
                        estimateRow(
                            icon: "mappin.circle.fill",
                            title: itemTitle(for: estimate.itemID),
                            detail: estimate.rationale,
                            amount: estimate.amountMinorUnits
                        )
                    }
                }

                if !draft.hotelEstimates.isEmpty {
                    Text(String(localized: "Unpriced hotels"))
                        .font(.headline)
                    ForEach(draft.hotelEstimates) { estimate in
                        estimateRow(
                            icon: "bed.double.fill",
                            title: hotelName(for: estimate.hotelID),
                            detail: estimate.rationale,
                            amount: estimate.amountMinorUnits
                        )
                    }
                }

                if !draft.dailyEstimates.isEmpty {
                    Text(String(localized: "Daily allowances"))
                        .font(.headline)
                    ForEach(draft.dailyEstimates) { estimate in
                        estimateRow(
                            icon: estimate.category.symbolName,
                            title: "D\(estimate.dayIndex + 1) · \(estimate.title)",
                            detail: estimate.rationale,
                            amount: estimate.amountMinorUnits
                        )
                    }
                }
            }
            .padding()
        }
    }

    private func estimateRow(icon: String, title: String, detail: String, amount: Int64) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.indigo)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(amount.formattedCurrency(code: trip.currencyCode))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .voyaraGlass(cornerRadius: 18, interactive: true)
    }

    private func loadDraft() async {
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

    private var budgetRequest: BudgetEstimateRequest {
        BudgetEstimateRequest(
            destinationName: trip.destinationName,
            currencyCode: trip.currencyCode,
            budgetMinorUnits: trip.budgetMinorUnits,
            days: trip.sortedDays.map { day in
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

    private func itemTitle(for id: UUID) -> String {
        trip.days.flatMap(\.items).first(where: { $0.id == id })?.title ?? String(localized: "Activity")
    }

    private func hotelName(for id: UUID) -> String {
        trip.hotels.first(where: { $0.id == id })?.name ?? String(localized: "Hotel")
    }

    private func apply() {
        guard let draft else { return }
        isApplying = true
        for estimate in draft.activityEstimates {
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
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isApplying = false
        }
    }
}

private struct ItineraryMapView: View {
    @Environment(\.voyaraServices) private var services
    let trip: Trip
    let day: ItineraryDay
    @Binding var selectedItemID: UUID?

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var routeLegs: [RouteLeg] = []
    @State private var routeError: String?
    @State private var isLoadingRoutes = false
    @State private var origin: Coordinate?
    @State private var locationMessage: String?

    private var items: [ItineraryItem] { day.sortedItems }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $cameraPosition, selection: $selectedItemID) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let markerTitle = "\(index + 1). \(item.title)"
                    Marker(markerTitle, systemImage: item.category.symbolName, coordinate: item.coordinate.clLocationCoordinate)
                        .tint(selectedItemID == item.id ? .orange : .indigo)
                        .tag(item.id)
                }
                ForEach(routeLegs) { leg in
                    MapPolyline(coordinates: leg.coordinates.map(\.clLocationCoordinate))
                        .stroke(.indigo.opacity(0.8), lineWidth: 5)
                }
            }
            .mapStyle(.standard)
            .mapControls {
                MapCompass()
                MapScaleView()
                MapUserLocationButton()
            }
            .ignoresSafeArea(edges: .bottom)
            .task(id: routeTaskKey) { await loadRoutes() }
            .onAppear { updateCamera() }

            VStack(spacing: 10) {
                if let routeError {
                    Label(routeError, systemImage: "wifi.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button {
                        Task { await useCurrentLocation() }
                    } label: {
                        Label(String(localized: "From my location"), systemImage: "location.fill")
                    }
                    .voyaraGlassButtonStyle()
                    .disabled(isLoadingRoutes || items.isEmpty)
                    Spacer()
                    if isLoadingRoutes { ProgressView() }
                    if !items.isEmpty {
                        Text(routeSummary)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .voyaraGlass(cornerRadius: 24, tint: .white.opacity(0.08), interactive: true)
            .padding()
        }
        .overlay(alignment: .top) {
            if let locationMessage {
                Text(locationMessage)
                    .font(.caption)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .voyaraGlass(cornerRadius: 18, tint: .orange.opacity(0.18), interactive: true)
                    .padding(.top, 12)
                    .transition(.opacity)
            }
        }
    }

    private var routeTaskKey: String {
        items.map { "\($0.id.uuidString)-\($0.latitude)-\($0.longitude)-\($0.transportModeRaw)" }.joined(separator: "|") + "-\(origin?.latitude ?? 0)"
    }

    private func updateCamera() {
        let coordinates = [trip.destinationCoordinate] + items.map(\.coordinate)
        guard let first = coordinates.first else { return }
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.04, (latitudes.max()! - latitudes.min()!) * 1.5),
            longitudeDelta: max(0.04, (longitudes.max()! - longitudes.min()!) * 1.5)
        )
        cameraPosition = .region(MKCoordinateRegion(center: first.clLocationCoordinate, span: span))
    }

    private func loadRoutes() async {
        guard items.count >= 2 || (origin != nil && !items.isEmpty) else {
            routeLegs = []
            return
        }
        isLoadingRoutes = true
        routeError = nil
        defer { isLoadingRoutes = false }
        var legs: [RouteLeg] = []
        var previous = origin ?? items.first!.coordinate
        let startingIndex = origin == nil ? 1 : 0
        do {
            for (index, item) in items.enumerated() where index >= startingIndex {
                let leg = try await services.routeService.calculate(from: previous, to: item.coordinate, mode: item.transportMode)
                legs.append(leg)
                previous = item.coordinate
            }
            routeLegs = legs
        } catch {
            routeLegs = legs
            routeError = error.localizedDescription
        }
    }

    private func useCurrentLocation() async {
        guard let location = await services.locationService.requestCurrentLocation() else {
            locationMessage = String(localized: "Location is unavailable. You can still route between saved places.")
            return
        }
        origin = location
        updateCamera()
        locationMessage = String(localized: "Using your location for the first route segment.")
    }

    private var routeSummary: String {
        let meters = routeLegs.reduce(0) { $0 + $1.distanceMeters }
        let seconds = routeLegs.reduce(0) { $0 + $1.expectedTravelTime }
        guard !routeLegs.isEmpty else { return String(localized: "Route preview") }
        let distance = meters >= 1000 ? String(format: "%.1f km", meters / 1000) : String(format: "%.0f m", meters)
        let minutes = max(1, Int(seconds / 60))
        return "\(distance) · \(minutes) min"
    }
}

private struct AIDraftSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    let trip: Trip
    let day: ItineraryDay
    let generateFullPlan: Bool

    @State private var summary = ""
    @State private var changes: [DraftChange] = []
    @State private var resolvedPlaces: [UUID: PlaceSnapshot] = [:]
    @State private var unresolved: [UUID: String] = [:]
    @State private var excluded: Set<UUID> = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isApplying = false

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 14) {
                        ProgressView()
                        Text(String(localized: "Preparing a draft…"))
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMessage {
                    ContentUnavailableView(String(localized: "AI draft unavailable"), systemImage: "sparkles", description: Text(errorMessage))
                } else {
                    draftContent
                }
            }
            .navigationTitle(generateFullPlan ? String(localized: "AI itinerary") : String(localized: "Day optimization"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Add to trip"), action: apply)
                        .voyaraProminentButtonStyle()
                        .disabled(isApplying || !canApply)
                        .accessibilityIdentifier("confirmAIDraftButton")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await loadDraft() }
    }

    private var draftContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 7) {
                    Label(String(localized: "Review before saving"), systemImage: "checkmark.shield")
                        .font(.headline)
                    Text(summary)
                        .foregroundStyle(.secondary)
                    Label(services.aiProviderLabel, systemImage: services.byokManager.isConfigured ? "key.fill" : "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.indigo)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .voyaraGlass(cornerRadius: 24, tint: .indigo.opacity(0.15), interactive: true)

                ForEach(changes) { change in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: change.kind == .add ? "plus.circle.fill" : "sparkles")
                            .foregroundStyle(change.kind == .add ? .green : .indigo)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(change.suggestion?.title ?? change.detail)
                                .font(.headline)
                            Text(change.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if let place = resolvedPlaces[change.id] {
                                Label(place.name, systemImage: "mappin.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            } else if let reason = unresolved[change.id] {
                                HStack {
                                    Label(reason, systemImage: "exclamationmark.triangle")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                    Spacer()
                                    Button(String(localized: "Exclude")) { excluded.insert(change.id) }
                                        .buttonStyle(.borderless)
                                        .font(.caption.weight(.semibold))
                                }
                            } else if excluded.contains(change.id) {
                                Text(String(localized: "Excluded"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(16)
                    .opacity(excluded.contains(change.id) ? 0.45 : 1)
                    .voyaraGlass(cornerRadius: 22, interactive: true)
                }

                Text(String(localized: "Voyara uses MapKit to verify every suggested place before it can be added."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    private var canApply: Bool {
        !changes.isEmpty && unresolved.keys.contains(where: { !excluded.contains($0) }) == false
    }

    private func loadDraft() async {
        do {
            if generateFullPlan {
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
                summary = draft.summary
                changes = draft.suggestions.map {
                    DraftChange(id: UUID(), kind: .add, targetItemID: nil, dayIndex: $0.dayIndex, suggestion: $0, detail: String(localized: "Suggested for day \($0.dayIndex + 1)."))
                }
            } else {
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
                summary = draft.summary
                changes = draft.changes
            }
            await resolvePlaces()
            isLoading = false
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    private func resolvePlaces() async {
        var resolvedKeys = Set<String>()
        for change in changes {
            guard let suggestion = change.suggestion else { continue }
            do {
                let region = SearchRegion(center: trip.destinationCoordinate, latitudeDelta: 0.6, longitudeDelta: 0.6)
                if let place = try await services.placeSearch.search(query: suggestion.searchQuery, around: region).first {
                    let key = placeDeduplicationKey(place)
                    let existingKeys = Set(
                        trip.days
                            .flatMap(\.items)
                            .filter { $0.id != change.targetItemID }
                            .map { placeDeduplicationKey($0.placeSnapshot()) }
                    )
                    if existingKeys.contains(key) || resolvedKeys.contains(key) {
                        unresolved[change.id] = String(localized: "This place is already used in this trip: \(place.name)")
                    } else {
                        resolvedPlaces[change.id] = place
                        resolvedKeys.insert(key)
                    }
                } else {
                    unresolved[change.id] = String(localized: "Place not found: \(suggestion.searchQuery)")
                }
            } catch {
                unresolved[change.id] = String(localized: "Place not found: \(suggestion.searchQuery)")
            }
        }
    }

    private var allTripActivitySnapshots: [ExistingActivitySnapshot] {
        trip.sortedDays.flatMap { day in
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
        if let mapKitIdentifier = place.mapKitIdentifier, !mapKitIdentifier.isEmpty {
            return "mapkit:\(mapKitIdentifier.lowercased())"
        }
        let normalizedName = place.name
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let latitude = String(format: "%.4f", place.coordinate.latitude)
        let longitude = String(format: "%.4f", place.coordinate.longitude)
        return "place:\(normalizedName)|\(latitude)|\(longitude)"
    }

    private func apply() {
        isApplying = true
        do {
            try modelContext.transaction {
                for change in changes where !excluded.contains(change.id) {
                    switch change.kind {
                    case .add:
                        add(suggestion: change.suggestion, place: resolvedPlaces[change.id], to: change.dayIndex)
                    case .update:
                        guard let item = item(withID: change.targetItemID),
                              let suggestion = change.suggestion,
                              let place = resolvedPlaces[change.id] else { continue }
                        update(item, with: suggestion, place: place)
                    case .move:
                        guard let item = item(withID: change.targetItemID),
                              let targetDay = trip.sortedDays.first(where: { $0.dayIndex == change.dayIndex }) else { continue }
                        let previousDay = item.day
                        if previousDay?.id != targetDay.id {
                            previousDay?.items.removeAll { $0.id == item.id }
                            targetDay.items.append(item)
                            item.day = targetDay
                            previousDay?.normalizeSortIndexes()
                        }
                        if let suggestion = change.suggestion, let place = resolvedPlaces[change.id] {
                            update(item, with: suggestion, place: place)
                        }
                        targetDay.normalizeSortIndexes()
                    case .remove:
                        guard let item = item(withID: change.targetItemID) else { continue }
                        let previousDay = item.day
                        previousDay?.items.removeAll { $0.id == item.id }
                        previousDay?.normalizeSortIndexes()
                        modelContext.delete(item)
                    }
                }
                trip.sortedDays.forEach { $0.normalizeSortIndexes() }
                try modelContext.save()
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isApplying = false
        }
    }

    private func item(withID id: UUID?) -> ItineraryItem? {
        guard let id else { return nil }
        return trip.days.flatMap(\.items).first { $0.id == id }
    }

    private func add(suggestion: ActivitySuggestion?, place: PlaceSnapshot?, to dayIndex: Int) {
        guard let suggestion, let place,
              let targetDay = trip.sortedDays.first(where: { $0.dayIndex == dayIndex }) else { return }
        let item = ItineraryItem(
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
        modelContext.insert(item)
    }

    private func update(_ item: ItineraryItem, with suggestion: ActivitySuggestion, place: PlaceSnapshot) {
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

#Preview {
    ContentView()
        .modelContainer(for: [Trip.self, ItineraryDay.self, ItineraryItem.self, HotelStay.self], inMemory: true)
        .environment(\.voyaraServices, VoyaraServices())
}
