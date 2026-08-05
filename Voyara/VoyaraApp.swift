//
//  VoyaraApp.swift
//  Voyara
//
//  Created by Chenkai Gao on 2026/8/4.
//

import SwiftUI
import SwiftData

private struct VoyaraServicesKey: EnvironmentKey {
    // A default keeps previews and isolated view tests usable without manually
    // constructing the composition root.
    static let defaultValue = VoyaraServices()
}

extension EnvironmentValues {
    var voyaraServices: VoyaraServices {
        get { self[VoyaraServicesKey.self] }
        set { self[VoyaraServicesKey.self] = newValue }
    }
}

@main
struct VoyaraApp: App {
    private let container: ModelContainer
    private let services: VoyaraServices

    init() {
        // The app keeps SwiftData local. Tests/previews opt into an in-memory
        // container through a launch argument or XCTest's process environment.
        let schema = Schema([Trip.self, ItineraryDay.self, ItineraryItem.self, HotelStay.self])
        let processInfo = ProcessInfo.processInfo
        let inMemory = processInfo.arguments.contains("-in-memory") || processInfo.environment["XCTestConfigurationFilePath"] != nil
        do {
            container = try ModelContainer(
                for: schema,
                configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory)
            )
        } catch {
            fatalError("Unable to create Voyara's model container: \(error)")
        }
        services = VoyaraServices()
    }

    var body: some Scene {
        // Services are injected once at the root so every child shares the same
        // Keychain manager and test replacements can be supplied in previews.
        WindowGroup {
            ContentView()
                .environment(\.voyaraServices, services)
        }
        .modelContainer(container)
    }
}
