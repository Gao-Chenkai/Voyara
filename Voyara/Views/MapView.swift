import MapKit
import SwiftUI

/// Map projection for one day. MapKit rendering is fed by value-only route
/// legs from the view model, so the view does not own routing policy.
struct ItineraryMapView: View {
    // Camera position is view-only state; route origin/legs belong to the model
    // because loading depends on injected service results.
    @StateObject private var viewModel: ItineraryMapViewModel
    @State private var cameraPosition: MapCameraPosition = .automatic
    @Binding var selectedItemID: UUID?

    init(
        trip: Trip,
        day: ItineraryDay,
        selectedItemID: Binding<UUID?>,
        routeService: any RouteCalculating,
        locationService: LocationService
    ) {
        _viewModel = StateObject(wrappedValue: ItineraryMapViewModel(
            trip: trip,
            day: day,
            routeService: routeService,
            locationService: locationService
        ))
        _selectedItemID = selectedItemID
    }

    var body: some View {
        // The map and bottom control card share one stack so route errors and
        // optional location actions remain visible without blocking markers.
        ZStack(alignment: .bottom) {
            Map(position: $cameraPosition, selection: $selectedItemID) {
                ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                    // Number markers by displayed order rather than persisted
                    // sortIndex so the map matches the list projection.
                    let markerTitle = "\(index + 1). \(item.title)"
                    Marker(
                        markerTitle,
                        systemImage: item.category.symbolName,
                        coordinate: item.coordinate.clLocationCoordinate
                    )
                    .tint(selectedItemID == item.id ? .orange : .indigo)
                    .tag(item.id)
                }
                ForEach(viewModel.routeLegs) { leg in
                    // Each leg is already a value-only polyline from the route
                    // service and can be rendered without MapKit route lifetime.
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
            .task(id: viewModel.routeTaskKey) { await viewModel.loadRoutes() }
            .onAppear { updateCamera() }

            VStack(spacing: 10) {
                // Errors are non-blocking: the saved place map remains useful
                // even when one route request fails.
                if let routeError = viewModel.routeError {
                    Label(routeError, systemImage: "wifi.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button {
                        Task { await viewModel.useCurrentLocation() }
                    } label: {
                        Label(String(localized: "From my location"), systemImage: "location.fill")
                    }
                    .voyaraGlassButtonStyle()
                    .disabled(viewModel.isLoadingRoutes || viewModel.items.isEmpty)
                    Spacer()
                    if viewModel.isLoadingRoutes { ProgressView() }
                    if !viewModel.items.isEmpty {
                        Text(viewModel.routeSummary)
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
            if let locationMessage = viewModel.locationMessage {
                Text(locationMessage)
                    .font(.caption)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .voyaraGlass(cornerRadius: 18, tint: .orange.opacity(0.18), interactive: true)
                    .padding(.top, 12)
                    .transition(.opacity)
            }
        }
        .onChange(of: viewModel.origin?.latitude) { _, _ in
            if let region = viewModel.region {
                cameraPosition = .region(region)
            }
        }
    }

    private func updateCamera() {
        // Apply the view-model region only after its coordinate calculation has
        // considered the destination and current day items.
        viewModel.updateCamera()
        if let region = viewModel.region {
            cameraPosition = .region(region)
        }
    }
}
