import XCTest
@testable import FogRide

@MainActor
final class PinnedRideTests: XCTestCase {
    private var store: PinnedRideStore!

    override func setUp() {
        super.setUp()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = PinnedRideStore(url: dir.appendingPathComponent("PinnedRide.json"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: store.url.deletingLastPathComponent())
        super.tearDown()
    }

    private func route(id: Int = 3) -> PlannedRoute {
        let a = Coord(lat: 52.5200, lon: 13.4050)
        let b = Coord(lat: 52.5250, lon: 13.4120)
        let c = Coord(lat: 52.5180, lon: 13.4190)
        return PlannedRoute(id: id, name: "Via Test Street", coords: [a, b, c, a],
                            runs: [.init(id: 0, isNew: true, coords: [a, b]), .init(id: 1, isNew: false, coords: [b, c, a])],
                            length: 2400, newMeters: 900, repeatMeters: 0, bikeMeters: 1200,
                            turns: 4, score: 1.5, edgeLengths: [7: 120.5, 9: 80])
    }

    func testStoreRoundTripsRide() throws {
        XCTAssertNil(store.load())
        let ride = PinnedRide(route: route(), start: route().coords[0], appleLeg: 2, pinnedAt: Date(timeIntervalSince1970: 1000))
        try store.save(ride)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded, ride)
        XCTAssertEqual(loaded.route.runs.map(\.isNew), [true, false])
        XCTAssertEqual(loaded.route.edgeLengths, [7: 120.5, 9: 80])
        XCTAssertEqual(loaded.route.length, 2400)
        store.clear()
        XCTAssertNil(store.load())
    }

    func testCorruptFileIsIgnored() throws {
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.url)
        XCTAssertNil(store.load())
        XCTAssertFalse(AppModel(pinStore: store).isPinned)
    }

    func testPinnedRouteReappearsAfterRelaunch() throws {
        let model = AppModel(pinStore: store)
        model.routes = [route(id: 1), route(id: 3)]
        model.selectedID = 3
        model.pinSelected()
        XCTAssertTrue(model.isPinned)
        XCTAssertEqual(model.routes.map(\.id), [3], "alternatives are dropped once a loop is pinned")
        model.advanceAppleLeg()

        // A fresh model stands in for the app being purged and reopened.
        let relaunched = AppModel(pinStore: store)
        XCTAssertTrue(relaunched.isPinned)
        XCTAssertEqual(relaunched.routes.map(\.id), [3])
        XCTAssertEqual(relaunched.selectedID, 3)
        XCTAssertEqual(relaunched.selected?.coords, route().coords)
        XCTAssertEqual(relaunched.plannedStart, route().coords[0])
        XCTAssertEqual(relaunched.appleLeg, 1)
    }

    func testPinnedRideIsNotReplanned() throws {
        let model = AppModel(pinStore: store)
        model.routes = [route()]
        model.selectedID = 3
        model.pinSelected()
        let phase = model.phase
        model.startFrom(Coord(lat: 48.1, lon: 11.5))
        XCTAssertEqual(model.phase, phase)
        XCTAssertEqual(model.routes.map(\.id), [3])
    }

    func testPinningTwiceKeepsTheFirstRide() throws {
        let model = AppModel(pinStore: store)
        model.routes = [route(id: 1), route(id: 3)]
        model.selectedID = 3
        model.pinSelected()
        model.selectedID = 1
        model.pinSelected()
        XCTAssertEqual(store.load()?.route.id, 3)
    }

    func testUnpinClearsDisk() throws {
        let model = AppModel(pinStore: store)
        model.routes = [route()]
        model.selectedID = 3
        model.pinSelected()
        model.advanceAppleLeg()
        model.unpin()
        XCTAssertFalse(model.isPinned)
        XCTAssertEqual(model.appleLeg, 0)
        XCTAssertNil(store.load())
        XCTAssertFalse(AppModel(pinStore: store).isPinned)
    }
}
