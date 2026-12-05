import Foundation

/// The whole library split by kind and group. Built off the main thread so a
/// 100,000-item playlist never freezes the interface.
struct Catalog {
    var items: [Item] = []
    var live: [Item] = []
    var movies: [Item] = []
    var series: [Item] = []
    var liveGroups: [String] = []
    var liveByGroup: [String: [Item]] = [:]

    static let empty = Catalog()

    init() {}

    init(items new: [Item]) {
        var seenIds = Set<String>()
        seenIds.reserveCapacity(new.count)
        var unique: [Item] = []
        unique.reserveCapacity(new.count)
        var groupsSeen = Set<String>()
        for i in new where seenIds.insert(i.id).inserted {
            unique.append(i)
            switch i.kind {
            case .live:
                live.append(i)
                if groupsSeen.insert(i.group).inserted { liveGroups.append(i.group) }
                liveByGroup[i.group, default: []].append(i)
            case .movie: movies.append(i)
            case .series: series.append(i)
            }
        }
        items = unique
    }
}

/// What the app knows about one source after its last refresh.
struct SourceStatus: Codable, Equatable {
    var lastSuccess: Date?
    var lastAttempt: Date?
    var itemCount: Int = 0
    var error: String?
    /// Xtream subscription end, when the server reports it.
    var expiry: Date?
    var maxConnections: Int?

    var isExpired: Bool { expiry.map { $0 < Date() } ?? false }
}

/// Result of loading one source.
struct SourceLoad {
    var items: [Item]
    var expiry: Date? = nil
    var maxConnections: Int? = nil
}

enum CatalogMerge {
    /// New items for the sources that loaded; the last good items for the sources that failed,
    /// so one broken server never empties the library.
    static func merge(previous: [Item], loaded: [UUID: [Item]], order: [UUID]) -> [Item] {
        let kept = Dictionary(grouping: previous.filter { loaded[$0.sourceId] == nil }, by: \.sourceId)
        var out: [Item] = []
        for id in order {
            out += loaded[id] ?? kept[id] ?? []
        }
        return out
    }
}

/// The two recent lists kept apart, so zapping through channels never pushes
/// a half-watched film out of Continue Watching.
enum RecentsPolicy {
    static let liveLimit = 20
    static let vodLimit = 30

    static func touch(_ item: Item, in list: [Item]) -> [Item] {
        var out = list.filter { $0.id != item.id }
        out.insert(item, at: 0)
        var live = 0, vod = 0
        return out.filter {
            if $0.kind == .live { live += 1; return live <= liveLimit }
            vod += 1
            return vod <= vodLimit
        }
    }
}
