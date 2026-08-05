import Foundation

enum TripDayCount {
    // This helper is shared by edit forms and tests so date-range rules remain
    // identical outside the SwiftData aggregate.
    static func value(startDate: Date, endDate: Date, timeZoneIdentifier: String) -> Int {
        // Count calendar midnights in the destination timezone, not 24-hour
        // intervals in UTC, so daylight-saving transitions do not change the
        // number of itinerary columns.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        // A reversed range still produces one editable day; validation decides
        // whether that range may be saved.
        return max(1, (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1)
    }
}
