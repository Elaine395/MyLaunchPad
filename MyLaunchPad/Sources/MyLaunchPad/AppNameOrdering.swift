import Foundation

enum AppNameOrdering {
    static func sorted(_ apps: [InstalledApp]) -> [InstalledApp] {
        apps.sorted { lhs, rhs in
            let result = lhs.name.localizedStandardCompare(rhs.name)
            if result != .orderedSame { return result == .orderedAscending }
            return lhs.id < rhs.id
        }
    }
}
