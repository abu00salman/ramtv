import SwiftUI

struct RootView: View {
    @AppStorage("appLanguage") private var language = AppLanguage.system.rawValue
    @State private var selectedTab = 0
    @EnvironmentObject var store: AppStore

    /// iOS 18+: the iPad tab bar can open as a sidebar (Apple TV style), and Search is its own tab.
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $selectedTab) {
                Tab(t("Home"), systemImage: "house.fill", value: 0) { HomeView() }
                Tab(t("Live"), systemImage: "antenna.radiowaves.left.and.right", value: 1) { LiveView() }
                Tab(t("Library"), systemImage: "film.stack", value: 2) { LibraryView() }
                Tab(t("Settings"), systemImage: "gearshape.fill", value: 4) { SettingsView() }
                Tab(value: 3, role: .search) { SearchView() }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            TabView(selection: $selectedTab) {
                HomeView().tabItem { Label(t("Home"), systemImage: "house.fill") }.tag(0)
                LiveView().tabItem { Label(t("Live"), systemImage: "antenna.radiowaves.left.and.right") }.tag(1)
                LibraryView().tabItem { Label(t("Library"), systemImage: "film.stack") }.tag(2)
                SearchView().tabItem { Label(t("Search"), systemImage: "magnifyingglass") }.tag(3)
                SettingsView().tabItem { Label(t("Settings"), systemImage: "gearshape.fill") }.tag(4)
            }
        }
    }

    var body: some View {
        tabs
        .id(language)
        .environment(\.locale, (AppLanguage(rawValue: language) ?? .system).locale)
        .environment(\.layoutDirection, (AppLanguage(rawValue: language) ?? .system).isArabic ? .rightToLeft : .leftToRight)
        .overlay(alignment: .top) {
            if store.loading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(t("Loading")).font(.footnote.weight(.semibold))
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.top, 8)
            }
        }
        .fullScreenCover(item: $store.nowPlaying) { PlayerScreen(req: $0) }
        .task { await store.bootstrap() }
        .onAppear {
            let s = store
            PlayerHub.shared.onRestore = { [weak s] in
                Task { @MainActor in s?.nowPlaying = s?.lastRequest }
            }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @AppStorage(HomeLayout.storageKey) private var layoutCode = HomeLayout.standard.encoded

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.sources.isEmpty {
                    EmptyStateView()
                } else if store.items.isEmpty && (store.restoring || store.loading) {
                    VStack(alignment: .leading, spacing: 28) {
                        RoundedRectangle(cornerRadius: 0)
                            .fill(Color.gray.opacity(0.15))
                            .frame(height: 420)
                        SkeletonShelf(poster: false)
                        SkeletonShelf()
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        FeaturedCarousel(items: store.featuredItems)
                        ForEach(HomeLayout(encoded: layoutCode).visible) { section($0) }
                    }
                    .padding(.bottom, 24)
                }
            }
            .ignoresSafeArea(edges: .top)
            .ramBackground()
            .toolbarBackground(.hidden, for: .navigationBar)
            .quickAppearanceToggle()
            .refreshable { await store.refresh() }
            .navigationDestination(for: Item.self) { SeriesDetailView(item: $0) }
        }
    }

    /// Titles already shown higher up are not repeated in the generic rows.
    private var shownAbove: Set<String> {
        Set(store.recents.map(\.id) + store.watchLater)
    }

    @ViewBuilder private func section(_ s: HomeSection) -> some View {
        switch s {
        case .continueWatching:
            ContinueShelf(items: store.recents.filter { $0.kind != .live })
        case .watchLater:
            ShelfView(title: s.title, items: store.watchLaterItems)
        case .recentChannels:
            ShelfView(title: s.title, items: store.recents.filter { $0.kind == .live })
        case .favorites:
            ShelfView(title: s.title, items: store.favorites.isEmpty ? [] : store.favoriteItems)
        case .movies:
            let skip = shownAbove
            ShelfView(title: s.title, items: Array(store.movies.lazy.filter { !skip.contains($0.id) }.prefix(24)))
        case .series:
            let skip = shownAbove
            ShelfView(title: s.title, items: Array(store.series.lazy.filter { !skip.contains($0.id) }.prefix(24)))
        case .channelGroups:
            ForEach(Array(store.liveGroups.prefix(5)), id: \.self) { g in
                ShelfView(title: g, items: Array((store.liveByGroup[g] ?? []).prefix(20)))
            }
        }
    }
}

struct ChannelRow: View {
    @EnvironmentObject var store: AppStore
    let item: Item
    let onTap: () -> Void
    @State private var onAir: EpgEntry?

    var body: some View {
        HStack(spacing: 12) {
            ArtThumb(item: item, fit: true)
                .frame(width: 64, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayTitle).font(.body.weight(.semibold)).lineLimit(1)
                    ForEach(item.badges, id: \.self) { b in
                        Text(b)
                            .font(.system(size: 10, weight: .heavy))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
                if let p = onAir {
                    Text(p.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    ProgressView(value: p.progress())
                        .tint(Color.ram)
                        .frame(maxWidth: 140)
                        .scaleEffect(x: 1, y: 0.6, anchor: .center)
                } else {
                    Text(item.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Button { store.toggleFavorite(item) } label: {
                Image(systemName: store.isFavorite(item) ? "heart.fill" : "heart")
                    .foregroundStyle(store.isFavorite(item) ? Color.ram : Color.secondary)
            }
            .buttonStyle(.borderless)
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .task(id: item.id) { onAir = await store.nowNext(for: item).now }
    }
}

struct LiveView: View {
    @EnvironmentObject var store: AppStore
    @State private var group: String? = nil
    @State private var favOnly = false
    @State private var query = ""
    @AppStorage("liveLayout") private var liveLayout = "list"

    private var filtered: [Item] {
        let base: [Item]
        if favOnly { base = store.live.filter { store.favorites.contains($0.id) } }
        else if let g = group { base = store.liveByGroup[g] ?? [] }
        else { base = store.live }
        let q = SearchText.normalize(query.trimmed)
        guard !q.isEmpty else { return base }
        return base.filter { SearchText.normalize($0.name).contains(q) }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(selected ? Color.ram : Color(uiColor: .secondarySystemBackground), in: Capsule())
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        chip(t("All"), selected: group == nil && !favOnly) { group = nil; favOnly = false }
                        chip("♥ " + t("Favorites"), selected: favOnly) { favOnly = true; group = nil }
                        ForEach(store.liveGroups, id: \.self) { g in
                            chip(g, selected: group == g && !favOnly) { group = g; favOnly = false }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(height: 52)
                let channels = filtered
                Group {
                    if liveLayout == "grid" {
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                                ForEach(channels) { item in
                                    ChannelGridCard(item: item) { store.play(item, in: channels) }
                                }
                            }
                            .padding(16)
                        }
                    } else {
                        List(channels) { item in
                            ChannelRow(item: item) { store.play(item, in: channels) }
                                .listRowBackground(Color.clear)
                        }
                        .listStyle(.plain)
                    }
                }
                .overlay { if channels.isEmpty { Text(t("No channels")).foregroundStyle(.secondary) } }
            }
            .ramBackground()
            .navigationTitle(t("Live"))
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: t("Search channels"))
            .quickAppearanceToggle()
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Picker(t("Channel layout"), selection: $liveLayout) {
                        Label(t("List"), systemImage: "list.bullet").tag("list")
                        Label(t("Grid"), systemImage: "square.grid.2x2").tag("grid")
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("live.layout")
                }
            }
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var store: AppStore
    @State private var tab = 0
    @State private var group: String? = nil

    private var source: [Item] { tab == 0 ? store.movies : store.series }
    private var groups: [String] {
        var seen = Set<String>()
        return source.map(\.group).filter { seen.insert($0).inserted }
    }
    private var shown: [Item] {
        guard let g = group else { return source }
        return source.filter { $0.group == g }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                // 3 columns on iPhone, more on iPad and in landscape (about 140 pt per poster).
                let cols = max(3, Int((geo.size.width - 32 + 12) / 152))
                let w = (geo.size.width - 32 - CGFloat(cols - 1) * 12) / CGFloat(cols)
                ScrollView {
                    Picker("", selection: $tab) {
                        Text(t("Movies")).tag(0)
                        Text(t("Series")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16).padding(.top, 8)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: cols), spacing: 16) {
                        ForEach(shown) { PosterCard(item: $0, width: w) }
                    }
                    .padding(16)
                }
            }
            .ramBackground()
            .navigationTitle(t("Library"))
            .quickAppearanceToggle()
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button(t("All")) { group = nil }
                        ForEach(groups, id: \.self) { g in Button(g) { group = g } }
                    } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                }
            }
            .onChange(of: tab) { _ in group = nil }
            .navigationDestination(for: Item.self) { SeriesDetailView(item: $0) }
        }
    }
}

struct SeriesDetailView: View {
    @EnvironmentObject var store: AppStore
    let item: Item
    @State private var episodes: [Episode] = []
    @State private var loading = true

    private var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ArtThumb(item: item)
                        .frame(width: 90, height: 135)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.displayTitle).font(.title2.bold())
                        BadgeRow(item: item)
                    }
                }
                .listRowBackground(Color.clear)
            }
            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            } else if episodes.isEmpty {
                Text(t("No episodes")).foregroundStyle(.secondary)
            }
            ForEach(seasons, id: \.self) { s in
                Section("\(t("Season")) \(s)") {
                    ForEach(episodes.filter { $0.season == s }) { e in
                        Button { store.play(episode: e, in: episodes, series: item.displayTitle) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.circle.fill").foregroundStyle(Color.ram)
                                Text("\(e.number). \(e.title)").lineLimit(2)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .ramBackground()
        .navigationTitle(item.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            episodes = await store.episodes(for: item)
            loading = false
        }
    }
}

struct SearchView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = ""
    @State private var results: [Item] = []

    var body: some View {
        NavigationStack {
            List(results) { item in
                if item.seriesId != nil {
                    NavigationLink(value: item) { row(item) }
                } else {
                    row(item).contentShape(Rectangle()).onTapGesture { store.play(item) }
                }
            }
            .listStyle(.plain)
            .ramBackground()
            .task(id: query) {
                let q = query
                guard q.trimmed.count >= 2 else { results = []; return }
                try? await Task.sleep(nanoseconds: 220_000_000)   // debounce typing
                if Task.isCancelled { return }
                let index = await store.searchIndex()
                let found = await Task.detached(priority: .userInitiated) { index.search(q) }.value
                if !Task.isCancelled { results = found }
            }
            .navigationTitle(t("Search"))
            .quickAppearanceToggle()
            .searchable(text: $query, prompt: t("Search channels, movies, series"))
            .navigationDestination(for: Item.self) { SeriesDetailView(item: $0) }
        }
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 12) {
            ArtThumb(item: item, fit: item.kind == .live)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle).lineLimit(1)
                Text(item.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAdd = false
    @AppStorage("appLanguage") private var language = AppLanguage.system.rawValue
    @AppStorage("liveLayout") private var liveLayout = "list"
    @AppStorage("appAppearance") private var appearance = AppAppearance.dark.rawValue

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return b.isEmpty ? v : "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.sources) { s in
                        SourceStatusRow(source: s, status: store.sourceStatus[s.id])
                    }
                    .onDelete { store.remove(at: $0) }
                    .onMove { store.moveSources(from: $0, to: $1) }
                    Button { showAdd = true } label: { Label(t("Add Source"), systemImage: "plus.circle.fill") }
                    Button { Task { await store.refresh() } } label: {
                        HStack {
                            Label(t("Refresh"), systemImage: "arrow.clockwise")
                            if store.loading { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(store.loading)
                } header: {
                    Text(t("Sources"))
                } footer: {
                    if let e = store.error { Text(e).foregroundStyle(.red) }
                }

                Section(t("Appearance")) {
                    Picker(t("Display mode"), selection: $appearance) {
                        Text(t("Follow system")).tag(AppAppearance.system.rawValue)
                        Text(t("Day mode")).tag(AppAppearance.light.rawValue)
                        Text(t("Night mode")).tag(AppAppearance.dark.rawValue)
                        Text(t("OLED black")).tag(AppAppearance.oled.rawValue)
                    }
                    Picker(t("Language"), selection: $language) {
                        Text(t("System language")).tag(AppLanguage.system.rawValue)
                        Text("العربية").tag(AppLanguage.arabic.rawValue)
                        Text("English").tag(AppLanguage.english.rawValue)
                    }
                    .accessibilityIdentifier("settings.language")
                    Picker(t("Channel layout"), selection: $liveLayout) {
                        Text(t("List")).tag("list")
                        Text(t("Grid")).tag("grid")
                    }
                    NavigationLink { HomeLayoutSettingsView() } label: {
                        Label(t("Home rows"), systemImage: "rectangle.grid.1x2")
                    }
                }

                Section(t("Storage")) {
                    LabeledContent(t("Saved library"),
                                   value: ByteCountFormatter.string(fromByteCount: store.cacheSize, countStyle: .file))
                    Button(t("Clear artwork cache")) { ArtworkService.shared.clear() }
                }

                Section {
                    NavigationLink { DiagnosticsView() } label: {
                        Label(t("Diagnostics"), systemImage: "speedometer")
                    }
                    NavigationLink { AdvancedSettingsView() } label: {
                        Label(t("Advanced"), systemImage: "slider.horizontal.3")
                    }
                }

                Section(t("About")) {
                    Text(t("RaM tv is a player only. It does not provide or include any channels, playlists or content. Use only sources you are authorized to access."))
                        .font(.footnote).foregroundStyle(.secondary)
                    LabeledContent("RaM tv", value: version)
                }
            }
            .scrollContentBackground(.hidden)
            .ramBackground()
            .navigationTitle(t("Settings"))
            .quickAppearanceToggle()
            .toolbar {
                if store.sources.count > 1 {
                    ToolbarItem(placement: .navigationBarTrailing) { EditButton() }
                }
            }
            .sheet(isPresented: $showAdd) { AddSourceView() }
        }
    }
}

/// One source with what the last refresh found: item count, last update, subscription end, error.
struct SourceStatusRow: View {
    let source: Source
    let status: SourceStatus?

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    private var detail: String {
        var parts: [String] = []
        if let st = status {
            if st.itemCount > 0 { parts.append("\(st.itemCount) " + t("items")) }
            if let d = st.lastSuccess {
                let f = Self.relative
                f.locale = AppLanguage.selected.locale
                parts.append(t("Updated") + " " + f.localizedString(for: d, relativeTo: Date()))
            }
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle()
                    .fill(status?.error != nil ? Color.red : (status?.isExpired == true ? Color.orange : Color.green))
                    .frame(width: 8, height: 8)
                    .opacity(status == nil ? 0 : 1)
                Text(source.name).font(.headline)
            }
            Text(source.type == .demo ? t("Demo") : (URL(string: source.url)?.host ?? source.url))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if !detail.isEmpty {
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
            if let exp = status?.expiry {
                Text((exp < Date() ? t("Subscription ended") : t("Subscription ends")) + " "
                     + exp.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(AppLanguage.selected.locale)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(exp < Date() ? .red : (exp.timeIntervalSinceNow < 7 * 86400 ? .orange : .secondary))
            }
            if let e = status?.error {
                Text(e).font(.caption2).foregroundStyle(.red).lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Options most people never need.
struct AdvancedSettingsView: View {
    @AppStorage("tmdbKey") private var tmdbKey = ""

    var body: some View {
        List {
            Section {
                TextField(t("TMDB API key (optional)"), text: $tmdbKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text(t("Artwork"))
            } footer: {
                Text(t("Posters and channel logos are fetched automatically. For best movie and series posters, add a free API key from themoviedb.org (Settings > API), then restart the app."))
            }
            Section(t("Credits")) {
                Link(t("Series metadata: TVmaze") + " (CC BY-SA)", destination: URL(string: "https://www.tvmaze.com/api")!)
                    .font(.caption)
                Text(t("This product uses the TMDB API but is not endorsed or certified by TMDB."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(t("Advanced"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AddSourceView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var type: SourceType = .m3u
    @State private var url = ""
    @State private var user = ""
    @State private var pass = ""
    @State private var checking = false
    @State private var problem: String?

    @State private var draft: Source?

    private func makeSource() -> Source {
        let fallback = type == .m3u ? "Playlist" : "Server"
        var s = Source(name: name.trimmed.isEmpty ? fallback : name.trimmed,
                       type: type, url: url.trimmed, username: user.trimmed)
        if let d = draft { s.id = d.id }
        return s
    }

    /// Tries the source first, so a typo is caught here instead of as an empty library.
    private func checkThenSave() async {
        let s = makeSource()
        draft = s
        if s.type == .xtream { Keychain.save(pass, for: s.id.uuidString) }
        checking = true
        problem = nil
        let issue = await AppStore.check(s)
        checking = false
        if let issue { problem = issue } else { commit() }
    }

    private func commit() {
        store.add(makeSource(), password: pass)
        dismiss()
    }

    private var valid: Bool {
        !url.trimmed.isEmpty && (type == .m3u || (!user.trimmed.isEmpty && !pass.isEmpty))
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(t("Source Type"), selection: $type) {
                    Text("M3U").tag(SourceType.m3u)
                    Text("Xtream").tag(SourceType.xtream)
                }
                .pickerStyle(.segmented)
                TextField(t("Name"), text: $name)
                TextField(type == .m3u ? t("Playlist URL") : t("Server URL"), text: $url)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if type == .xtream {
                    TextField(t("Username"), text: $user)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(t("Password"), text: $pass)
                }
                if checking {
                    HStack { ProgressView(); Text(t("Checking the source...")).foregroundStyle(.secondary) }
                }
                if let p = problem {
                    Section {
                        Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Button(t("Save anyway")) { commit() }
                    }
                }
            }
            .navigationTitle(t("Add Source"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("Cancel")) { draft.map { Keychain.delete($0.id.uuidString) }; dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("Save")) { Task { await checkThenSave() } }
                        .disabled(!valid || checking)
                }
            }
        }
    }
}
