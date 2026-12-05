import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    /// Cinematic night mode on pure black: OLED pixels switch off.
    case oled
    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark, .oled: return .dark
        }
    }

    static var selected: AppAppearance {
        AppAppearance(rawValue: UserDefaults.standard.string(forKey: "appAppearance") ?? "") ?? .dark
    }
}

/// RaM tv brand colours.
enum RaMPalette {
    static let blue = Color(red: 0x24 / 255.0, green: 0x54 / 255.0, blue: 1)
    static let softGray = Color(red: 0xF2 / 255.0, green: 0xF2 / 255.0, blue: 0xF7 / 255.0)
    static let midnight = Color(red: 0x10 / 255.0, green: 0x10 / 255.0, blue: 0x14 / 255.0)
}

/// Page background for the chosen appearance: Pure White by day, Midnight at night, black in OLED mode.
struct RaMBackground: ViewModifier {
    @AppStorage("appAppearance") private var appearance = AppAppearance.dark.rawValue
    @Environment(\.colorScheme) private var scheme

    static func color(appearance: AppAppearance, scheme: ColorScheme) -> Color {
        if appearance == .oled { return .black }
        return scheme == .dark ? RaMPalette.midnight : .white
    }

    func body(content: Content) -> some View {
        content.background(Self.color(appearance: AppAppearance(rawValue: appearance) ?? .dark, scheme: scheme).ignoresSafeArea())
    }
}

/// Card / chip fill that sits on top of the page background.
struct RaMSurface {
    static func color(_ scheme: ColorScheme, oled: Bool) -> Color {
        if scheme == .light { return RaMPalette.softGray }
        return oled ? Color(white: 0.09) : Color(white: 0.13)
    }
}

extension View {
    func ramBackground() -> some View { modifier(RaMBackground()) }
}

struct QuickAppearanceButton: View {
    @AppStorage("appAppearance") private var appearance = AppAppearance.dark.rawValue
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            appearance = colorScheme == .dark ? AppAppearance.light.rawValue : AppAppearance.dark.rawValue
        } label: {
            Image(systemName: colorScheme == .dark ? "sun.max" : "moon")
                .frame(width: 36, height: 36)
        }
        .accessibilityLabel(t(colorScheme == .dark ? "Day mode" : "Night mode"))
        .accessibilityIdentifier("appearance.quickToggle")
    }
}

extension View {
    func quickAppearanceToggle() -> some View {
        toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                QuickAppearanceButton()
            }
        }
    }
}
