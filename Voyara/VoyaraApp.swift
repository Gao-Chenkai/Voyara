//
//  VoyaraApp.swift
//  Voyara
//
//  Created by Chenkai Gao on 2026/8/4.
//

import SwiftUI
import SwiftData

private struct VoyaraServicesKey: EnvironmentKey {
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
        WindowGroup {
            ContentView()
                .environment(\.voyaraServices, services)
        }
        .modelContainer(container)
    }
}
