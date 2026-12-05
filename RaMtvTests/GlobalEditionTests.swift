import XCTest
import SwiftUI
@testable import RaMtv

final class GlobalEditionTests: XCTestCase {
    private let a = UUID()
    private let b = UUID()

    private func item(_ id: String, _ kind: Kind = .live, group: String = "G", source: UUID? = nil) -> Item {
        Item(id: id, name: id, logo: nil, group: group, url: "http://x/\(id)", kind: kind, seriesId: nil, sourceId: source ?? a)
    }

    // MARK: Catalog

    func testCatalogSplitsKindsKeepsGroupOrderAndDropsDuplicates() {
        let c = Catalog(items: [item("1", group: "News"), item("2", .movie), item("1"), item("3", group: "Sport"),
                                item("4", .series), item("5", group: "News")])
        XCTAssertEqual(c.items.map(\.id), ["1", "2", "3", "4", "5"])
        XCTAssertEqual(c.live.map(\.id), ["1", "3", "5"])
        XCTAssertEqual(c.movies.map(\.id), ["2"])
        XCTAssertEqual(c.series.map(\.id), ["4"])
        XCTAssertEqual(c.liveGroups, ["News", "Sport"])
        XCTAssertEqual(c.liveByGroup["News"]?.map(\.id), ["1", "5"])
    }

    func testCatalogHandlesHundredThousandItemsQuickly() {
        let many = (0..<100_000).map { item("\($0)", $0 % 3 == 0 ? .live : .movie, group: "g\($0 % 200)") }
        let start = Date()
        let c = Catalog(items: many)
        XCTAssertEqual(c.items.count, 100_000)
        XCTAssertEqual(c.liveGroups.count, 200)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3.0)
    }

    // MARK: Refresh merge

    func testFailedSourceKeepsItsPreviousItems() {
        let previous = [item("a1", source: a), item("b1", source: b)]
        let merged = CatalogMerge.merge(previous: previous, loaded: [a: [item("a2", source: a)]], order: [a, b])
        XCTAssertEqual(merged.map(\.id), ["a2", "b1"])
    }

    func testRemovedSourceDisappears() {
        let previous = [item("a1", source: a), item("b1", source: b)]
        let merged = CatalogMerge.merge(previous: previous, loaded: [a: [item("a1", source: a)]], order: [a])
        XCTAssertEqual(merged.map(\.id), ["a1"])
    }

    // MARK: Recents

    func testZappingChannelsDoesNotPushFilmsOutOfContinueWatching() {
        var list = [item("film", .movie)]
        for i in 0..<50 { list = RecentsPolicy.touch(item("ch\(i)"), in: list) }
        XCTAssertTrue(list.contains { $0.id == "film" })
        XCTAssertEqual(list.filter { $0.kind == .live }.count, RecentsPolicy.liveLimit)
        XCTAssertEqual(list.first?.id, "ch49")
    }

    func testTouchMovesExistingItemToFront() {
        let list = RecentsPolicy.touch(item("1"), in: [item("2"), item("1"), item("3")])
        XCTAssertEqual(list.map(\.id), ["1", "2", "3"])
    }

    // MARK: Home layout

    func testHomeLayoutRoundTripAndHiddenRows() {
        var l = HomeLayout.standard
        l.order.move(fromOffsets: IndexSet(integer: 4), toOffset: 0)
        l.hidden.insert(.series)
        let back = HomeLayout(encoded: l.encoded)
        XCTAssertEqual(back, l)
        XCTAssertEqual(back.order.first, .movies)
        XCTAssertFalse(back.visible.contains(.series))
    }

    func testHomeLayoutAddsNewRowsAndIgnoresUnknown() {
        let l = HomeLayout(encoded: "favorites,bogus,-movies")
        XCTAssertEqual(l.order.first, .favorites)
        XCTAssertEqual(Set(l.order), Set(HomeSection.allCases))
        XCTAssertEqual(l.hidden, [.movies])
    }

    // MARK: Appearance

    func testOledIsDarkOnPureBlack() {
        XCTAssertEqual(AppAppearance.oled.colorScheme, .dark)
        XCTAssertEqual(RaMBackground.color(appearance: .oled, scheme: .dark), .black)
        XCTAssertEqual(RaMBackground.color(appearance: .light, scheme: .light), .white)
    }

    func testNewArabicStringsExist() {
        let saved = UserDefaults.standard.object(forKey: "appLanguage")
        defer { UserDefaults.standard.set(saved, forKey: "appLanguage") }
        UserDefaults.standard.set("ar", forKey: "appLanguage")
        for key in ["Watch Later", "Home rows", "OLED black", "Advanced", "Storage", "Sleep timer"] {
            XCTAssertNotEqual(t(key), key, key)
        }
    }
}
