import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var sources: [Source] = []
    @Published private(set) var items: [Item] = []
    @Published private(set) var live: [Item] = []
    @Published private(set) var movies: [Item] = []
    @Published private(set) var series: [Item] = []
    @Published private(set) var liveGroups: [String] = []
    private(set) var liveByGroup: [String: [Item]] = [:]
    private var itemsVersion = 0
    private var indexCache: (version: Int, index: SearchIndex)?
    @Published var favorites: Set<String> = []
    @Published var recents: [Item] = []
    /// Ordered item ids the user saved for later (newest first).
    @Published private(set) var watchLater: [String] = []
    @Published private(set) var sourceStatus: [UUID: SourceStatus] = [:]
    /// True until the saved library has been read from disk.
    @Published private(set) var restoring = true
    @Published var loading = false
    @Published var error: String?
    @Published var nowPlaying: PlayRequest?
    @Published var queue: [Item] = []
    @Published var epQueue: [Episode] = []
    var epIndex = 0
    var epSeries = ""
    var queueIndex = 0
    var lastRequest: PlayRequest?

    private let defaults = UserDefaults.standard

    init() {
        if let d = defaults.data(forKey: "sources"),
           let s = try? JSONDecoder().decode([Source].self, from: d) { sources = s }
        favorites = Set(defaults.stringArray(forKey: "favorites") ?? [])
        if let d = defaults.data(forKey: "recents"),
           let r = try? JSONDecoder().decode([Item].self, from: d) { recents = r }
        watchLater = defaults.stringArray(forKey: "watchLater") ?? []
        if let d = defaults.data(forKey: "sourceStatus"),
           let m = try? JSONDecoder().decode([String: SourceStatus].self, from: d) {
            sourceStatus = Dictionary(uniqueKeysWithValues: m.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } })
        }
    }

    /// Shows the saved library first (read and indexed off the main thread), then refreshes when stale.
    func bootstrap() async {
        if items.isEmpty {
            let url = cacheURL
            let catalog = await Task.detached(priority: .userInitiated) { () -> Catalog? in
                guard let d = try? Data(contentsOf: url),
                      let list = try? JSONDecoder().decode([Item].self, from: d) else { return nil }
                return Catalog(items: list)
            }.value
            if let c = catalog, items.isEmpty { apply(c) }
        }
        restoring = false
        guard !sources.isEmpty else { return }
        let age = Date().timeIntervalSince1970 - defaults.double(forKey: "lastRefresh")
        if items.isEmpty || age > 6 * 3600 || defaults.integer(forKey: "dataVersion") != 3 {
            await refresh()
        }
    }

    var canStep: Bool { queue.count > 1 || epQueue.count > 1 }

    /// Up to eight titles for the rotating hero: what you were watching first, then titles with artwork.
    var featuredItems: [Item] {
        var seen = Set<String>()
        var out: [Item] = []
        let pool = recents.filter { $0.kind != .live }
            + movies.prefix(60).filter { $0.logo != nil }
            + series.prefix(60).filter { $0.logo != nil }
        for i in pool where out.count < 8 && seen.insert(i.id).inserted { out.append(i) }
        if out.isEmpty, let h = heroItem { out = [h] }
        return out
    }

    func removeFromRecents(_ item: Item) {
        recents.removeAll { $0.id == item.id }
        if let d = try? JSONEncoder().encode(recents) { defaults.set(d, forKey: "recents") }
    }

    var heroItem: Item? {
        recents.first
            ?? movies.first(where: { $0.logo != nil && $0.url != nil })
            ?? live.first(where: { $0.logo != nil })
            ?? live.first
    }

    var favoriteItems: [Item] { items.filter { favorites.contains($0.id) } }

    var watchLaterItems: [Item] {
        let byId = Dictionary(items.lazy.filter { self.watchLater.contains($0.id) }.map { ($0.id, $0) },
                              uniquingKeysWith: { a, _ in a })
        return watchLater.compactMap { byId[$0] }
    }

    func isInWatchLater(_ item: Item) -> Bool { watchLater.contains(item.id) }

    func toggleWatchLater(_ item: Item) {
        if let i = watchLater.firstIndex(of: item.id) { watchLater.remove(at: i) } else { watchLater.insert(item.id, at: 0) }
        defaults.set(watchLater, forKey: "watchLater")
    }

    // MARK: Sources

    func add(_ s: Source, password: String = "") {
        if !password.isEmpty { Keychain.save(password, for: s.id.uuidString) }
        sources.append(s)
        saveSources()
        Task { await refresh() }
    }

    func remove(at offsets: IndexSet) {
        let gone = Set(offsets.map { sources[$0].id })
        for id in gone {
            Keychain.delete(id.uuidString)
            sourceStatus[id] = nil
        }
        sources.remove(atOffsets: offsets)
        saveSources()
        saveStatus()
        // Drop only that source's items; the others stay without a network round trip.
        let rest = items.filter { !gone.contains($0.sourceId) }
        Task {
            let c = await Task.detached(priority: .userInitiated) { Catalog(items: rest) }.value
            apply(c)
            saveCache()
        }
    }

    func moveSources(from: IndexSet, to: Int) {
        sources.move(fromOffsets: from, toOffset: to)
        saveSources()
    }

    private var refreshTask: Task<Void, Never>?

    /// Loads every source at the same time. A source that fails keeps its last good items.
    func refresh() async {
        if let running = refreshTask { await running.value; return }
        let task = Task { await performRefresh() }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func performRefresh() async {
        guard !sources.isEmpty else { apply(.empty); saveCache(); return }
        loading = true
        error = nil
        let list = sources
        var loaded: [UUID: [Item]] = [:]
        var errors: [String] = []
        await withTaskGroup(of: (Source, Result<SourceLoad, Error>).self) { group in
            for src in list {
                group.addTask { (src, await Self.load(src)) }
            }
            for await (src, result) in group {
                var st = sourceStatus[src.id] ?? SourceStatus()
                st.lastAttempt = Date()
                switch result {
                case .success(let r):
                    loaded[src.id] = r.items
                    st.lastSuccess = Date()
                    st.itemCount = r.items.count
                    st.error = nil
                    if r.expiry != nil { st.expiry = r.expiry }
                    if r.maxConnections != nil { st.maxConnections = r.maxConnections }
                case .failure(let e):
                    st.error = e.localizedDescription
                    errors.append("\(src.name): \(e.localizedDescription)")
                }
                sourceStatus[src.id] = st
            }
        }
        let previous = items
        let order = list.map(\.id)
        let catalog = await Task.detached(priority: .userInitiated) {
            Catalog(items: CatalogMerge.merge(previous: previous, loaded: loaded, order: order))
        }.value
        apply(catalog)
        saveCache()
        saveStatus()
        error = errors.isEmpty ? nil : errors.joined(separator: "\n")
        if errors.isEmpty {
            defaults.set(Date().timeIntervalSince1970, forKey: "lastRefresh")
            defaults.set(3, forKey: "dataVersion")
        }
        loading = false
    }

    /// Checks a new source before it is saved. Returns nil when it answered with content, else the reason.
    nonisolated static func check(_ src: Source) async -> String? {
        switch await load(src) {
        case .success(let r):
            if r.items.isEmpty { return t("The source answered but has no channels or titles.") }
            if let e = r.expiry, e < Date() { return t("Subscription ended") }
            return nil
        case .failure(let e):
            return e.localizedDescription
        }
    }

    nonisolated private static func load(_ src: Source) async -> Result<SourceLoad, Error> {
        do {
            switch src.type {
            case .m3u: return .success(SourceLoad(items: try await loadM3U(src)))
            case .xtream: return .success(try await XtreamClient(source: src).fetchAll(sourceId: src.id))
            case .demo: return .success(SourceLoad(items: Demo.items(sourceId: src.id)))
            }
        } catch {
            return .failure(error)
        }
    }

    nonisolated private static func loadM3U(_ src: Source) async throws -> [Item] {
        guard let u = makeURL(src.url) else { throw URLError(.badURL) }
        var req = URLRequest(url: u, timeoutInterval: 90)
        req.setValue("RaMtv/1.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let id = src.id
        return M3UParser.parse(text, sourceId: id)
    }

    func episodes(for item: Item) async -> [Episode] {
        guard let sid = item.seriesId,
              let src = sources.first(where: { $0.id == item.sourceId }) else { return [] }
        return (try? await XtreamClient(source: src).episodes(seriesId: sid)) ?? []
    }

    // MARK: Playback

    /// The URL stays exactly as the source provides it. `Engine.initial` decides whether to try HLS first
    /// and keeps the original URL as the VLC fallback.
    func makeRequest(_ item: Item) -> PlayRequest? {
        guard let s = item.url, let u = makeURL(s) else { return nil }
        return PlayRequest(title: item.displayTitle, url: u, isLive: item.kind == .live, item: item,
                           resumeKey: item.kind == .live ? nil : item.id)
    }

    private func touchRecents(_ item: Item) {
        recents = RecentsPolicy.touch(item, in: recents)
        if let d = try? JSONEncoder().encode(recents) { defaults.set(d, forKey: "recents") }
    }

    func play(_ item: Item, in list: [Item]? = nil) {
        guard let req = makeRequest(item) else { return }
        if item.kind == .live {
            queue = list ?? (liveByGroup[item.group] ?? [])
            queueIndex = queue.firstIndex(where: { $0.id == item.id }) ?? 0
        } else {
            queue = []
        }
        epQueue = []
        lastRequest = req
        nowPlaying = req
        touchRecents(item)
    }

    func zap(by delta: Int) -> PlayRequest? {
        if !epQueue.isEmpty {
            let n = epIndex + delta
            guard epQueue.indices.contains(n), let r = episodeRequest(epQueue[n]) else { return nil }
            epIndex = n
            lastRequest = r
            return r
        }
        guard !queue.isEmpty else { return nil }
        queueIndex = (queueIndex + delta + queue.count) % queue.count
        return startQueued(queue[queueIndex])
    }

    func jump(to item: Item) -> PlayRequest? {
        if let i = queue.firstIndex(where: { $0.id == item.id }) { queueIndex = i }
        return startQueued(item)
    }

    private func startQueued(_ item: Item) -> PlayRequest? {
        guard let r = makeRequest(item) else { return nil }
        lastRequest = r
        touchRecents(item)
        return r
    }

    private func episodeRequest(_ e: Episode) -> PlayRequest? {
        guard let u = makeURL(e.url) else { return nil }
        let label = epSeries.isEmpty ? e.title : "\(epSeries) S\(e.season)E\(e.number)"
        return PlayRequest(title: label, url: u, isLive: false, item: nil, resumeKey: "ep|\(e.id)", isEpisode: true)
    }

    func play(episode: Episode, in list: [Episode], series: String) {
        queue = []
        epQueue = list
        epIndex = list.firstIndex(of: episode) ?? 0
        epSeries = series
        guard let r = episodeRequest(episode) else { return }
        lastRequest = r
        nowPlaying = r
    }

    /// Programme on air now and next, for Xtream live channels (cached ten minutes).
    func nowNext(for item: Item) async -> (now: EpgEntry?, next: EpgEntry?) {
        let source = sources.first(where: { $0.id == item.sourceId })
        return EpgParser.nowNext(await EpgCache.shared.entries(for: item, source: source))
    }

    func isFavorite(_ item: Item) -> Bool { favorites.contains(item.id) }

    func toggleFavorite(_ item: Item) {
        if favorites.contains(item.id) { favorites.remove(item.id) } else { favorites.insert(item.id) }
        defaults.set(Array(favorites), forKey: "favorites")
    }

    // MARK: Persistence

    private func saveSources() {
        if let d = try? JSONEncoder().encode(sources) { defaults.set(d, forKey: "sources") }
    }

    private func saveStatus() {
        let m = Dictionary(uniqueKeysWithValues: sourceStatus.map { ($0.key.uuidString, $0.value) })
        if let d = try? JSONEncoder().encode(m) { defaults.set(d, forKey: "sourceStatus") }
    }

    /// Size of the saved library on disk, in bytes.
    var cacheSize: Int64 {
        (try? FileManager.default.attributesOfItem(atPath: cacheURL.path)[.size] as? Int64) ?? 0
    }

    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("items.json")
    }

    private func saveCache() {
        let snapshot = items
        let url = cacheURL
        Task.detached {
            if let d = try? JSONEncoder().encode(snapshot) { try? d.write(to: url) }
        }
    }

    private func apply(_ c: Catalog) {
        items = c.items
        live = c.live
        movies = c.movies
        series = c.series
        liveGroups = c.liveGroups
        liveByGroup = c.liveByGroup
        itemsVersion += 1
    }

    /// Search index built off the main thread and cached until the catalogue changes.
    func searchIndex() async -> SearchIndex {
        if let c = indexCache, c.version == itemsVersion { return c.index }
        let snapshot = items
        let version = itemsVersion
        let index = await Task.detached(priority: .userInitiated) { SearchIndex(items: snapshot) }.value
        if version == itemsVersion { indexCache = (version, index) }
        return index
    }
}
