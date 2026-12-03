import Foundation

/// A loop the rider has set out on. It is saved to disk as soon as it is handed to a navigation
/// app, so that if iOS purges FogRide mid-ride, reopening the app shows the same loop instead of
/// planning fresh ones from wherever the rider now is.
struct PinnedRide: Codable, Equatable, Sendable {
    var route: PlannedRoute
    /// Where the loop starts and ends.
    var start: Coord
    /// The Apple Maps leg the button opens next.
    var appleLeg: Int
    var pinnedAt: Date

    static func == (a: PinnedRide, b: PinnedRide) -> Bool {
        a.route.id == b.route.id && a.route.coords == b.route.coords && a.start == b.start
            && a.appleLeg == b.appleLeg && a.pinnedAt == b.pinnedAt
    }
}

/// Reads and writes the pinned ride as a JSON file.
struct PinnedRideStore: Sendable {
    let url: URL

    static let standard = PinnedRideStore(
        url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PinnedRide.json"))

    func load() -> PinnedRide? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PinnedRide.self, from: data)
    }

    func save(_ ride: PinnedRide) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(ride).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
