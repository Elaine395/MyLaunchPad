import AppKit
import Foundation

// Rebuildable index, separate from the user's persistent category layout.
struct CachedAppIndex: Codable {
    var formatVersion = 1
    var apps: [InstalledApp]
}

enum AppIndexDiskCache {
    private static let writer = DispatchQueue(label: "MyLaunchPad.index-writer", qos: .utility)

    static func save(_ snapshot: CachedAppIndex, to destination: URL) {
        writer.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: destination, options: .atomic)
            }
        }
    }
}

@MainActor
final class AppIconCache {
    static let shared = AppIconCache()
    private let images = NSCache<NSString, NSImage>()

    private init() { images.countLimit = 256 }

    func icon(for app: InstalledApp) -> NSImage {
        let key = app.path as NSString
        if let cached = images.object(forKey: key) { return cached }
        let image = NSWorkspace.shared.icon(forFile: app.path)
        images.setObject(image, forKey: key)
        return image
    }

    func invalidateChanges(from oldApps: [InstalledApp], to newApps: [InstalledApp]) {
        let current = Dictionary(newApps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for app in oldApps where current[app.id] != app {
            images.removeObject(forKey: app.path as NSString)
        }
    }
}

// Keep writes in order, off the UI thread; drain before reload or normal termination.
enum LayoutDiskWriter {
    private static let writer = DispatchQueue(label: "MyLaunchPad.layout-writer", qos: .utility)

    static func save(_ snapshot: SavedLayout, to destination: URL,
                     onError: @escaping @Sendable (Error) -> Void) {
        writer.async {
            do {
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: destination, options: .atomic)
            } catch { onError(error) }
        }
    }

    static func flush() { writer.sync {} }
}
