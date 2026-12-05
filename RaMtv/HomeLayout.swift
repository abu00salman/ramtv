import SwiftUI

/// Home page rows the user can reorder or hide (Settings > Home).
enum HomeSection: String, CaseIterable, Identifiable, Codable {
    case continueWatching, watchLater, recentChannels, favorites, movies, series, channelGroups

    var id: String { rawValue }

    var title: String {
        switch self {
        case .continueWatching: return t("Continue Watching")
        case .watchLater: return t("Watch Later")
        case .recentChannels: return t("Recent Channels")
        case .favorites: return t("Favorites")
        case .movies: return t("Movies")
        case .series: return t("Series")
        case .channelGroups: return t("Channel groups")
        }
    }

    var icon: String {
        switch self {
        case .continueWatching: return "play.circle"
        case .watchLater: return "clock"
        case .recentChannels: return "clock.arrow.circlepath"
        case .favorites: return "heart"
        case .movies: return "film"
        case .series: return "tv"
        case .channelGroups: return "antenna.radiowaves.left.and.right"
        }
    }
}

/// Order and visibility of the home rows, stored as "id,id,-id" (a leading "-" hides the row).
struct HomeLayout: Equatable {
    var order: [HomeSection]
    var hidden: Set<HomeSection>

    static let storageKey = "homeLayout"
    static let standard = HomeLayout(order: HomeSection.allCases, hidden: [])

    init(order: [HomeSection], hidden: Set<HomeSection>) {
        self.order = order
        self.hidden = hidden
    }

    init(encoded: String) {
        var order: [HomeSection] = []
        var hidden = Set<HomeSection>()
        for part in encoded.split(separator: ",") {
            let off = part.hasPrefix("-")
            guard let s = HomeSection(rawValue: String(off ? part.dropFirst() : part)), !order.contains(s) else { continue }
            order.append(s)
            if off { hidden.insert(s) }
        }
        // Rows added in a later version appear at the end.
        for s in HomeSection.allCases where !order.contains(s) { order.append(s) }
        self.init(order: order, hidden: hidden)
    }

    var encoded: String {
        order.map { hidden.contains($0) ? "-\($0.rawValue)" : $0.rawValue }.joined(separator: ",")
    }

    var visible: [HomeSection] { order.filter { !hidden.contains($0) } }
}

/// Placeholder shapes shown while the library is read for the first time.
struct SkeletonShelf: View {
    var poster = true
    @State private var phase = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .frame(width: 140, height: 18)
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(0..<6, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .frame(width: poster ? 124 : 200, height: poster ? 186 : 112)
                    }
                }
                .padding(.horizontal, 16)
            }
            .disabled(true)
        }
        .foregroundStyle(Color.gray.opacity(phase ? 0.22 : 0.12))
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { phase = true }
        }
        .accessibilityHidden(true)
    }
}

/// Settings screen that reorders and hides home rows.
struct HomeLayoutSettingsView: View {
    @AppStorage(HomeLayout.storageKey) private var stored = HomeLayout.standard.encoded

    private var layout: HomeLayout { HomeLayout(encoded: stored) }

    var body: some View {
        List {
            Section {
                ForEach(layout.order) { s in
                    Toggle(isOn: Binding(
                        get: { !layout.hidden.contains(s) },
                        set: { on in
                            var l = layout
                            if on { l.hidden.remove(s) } else { l.hidden.insert(s) }
                            stored = l.encoded
                        })) {
                        Label(s.title, systemImage: s.icon)
                    }
                }
                .onMove { from, to in
                    var l = layout
                    l.order.move(fromOffsets: from, toOffset: to)
                    stored = l.encoded
                }
            } footer: {
                Text(t("Drag to reorder. Switch off rows you don't need."))
            }
            Section {
                Button(t("Reset to default")) { stored = HomeLayout.standard.encoded }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(t("Home rows"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
