import SwiftUI

struct ThemePalette {
    let preferredColorScheme: ColorScheme?
    let canvas: Color
    let canvasEnd: Color
    let rail: Color
    let panel: Color
    let control: Color
    let controlStrong: Color
    let stroke: Color
    let accent: Color
    let badge: Color
    let primaryText: Color
    let secondaryText: Color
    let tertiaryText: Color
}

enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark
    case terra
    case dracula
    case nord
    case gruvbox
    case catppuccin
    case solarizedDark
    case solarizedLight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Sistema"
        case .light: return "Claro"
        case .dark: return "Escuro"
        case .terra: return "Terra"
        case .dracula: return "Dracula"
        case .nord: return "Nord"
        case .gruvbox: return "Gruvbox"
        case .catppuccin: return "Catppuccin Mocha"
        case .solarizedDark: return "Solarized Dark"
        case .solarizedLight: return "Solarized Light"
        }
    }

    var preferredColorScheme: ColorScheme? { palette.preferredColorScheme }

    var palette: ThemePalette {
        switch self {
        case .system:
            return ThemePalette(
                preferredColorScheme: nil,
                canvas: Color(nsColor: .windowBackgroundColor),
                canvasEnd: Color(nsColor: .windowBackgroundColor),
                rail: Color(nsColor: .underPageBackgroundColor),
                panel: Color(nsColor: .controlBackgroundColor),
                control: Color.primary.opacity(0.055),
                controlStrong: Color.primary.opacity(0.09),
                stroke: Color.primary.opacity(0.10),
                accent: Color.accentColor,
                badge: Color(red: 0.92, green: 0.18, blue: 0.28),
                primaryText: Color.primary,
                secondaryText: Color.secondary,
                tertiaryText: Color.primary.opacity(0.34)
            )
        case .light:
            return ThemePalette(
                preferredColorScheme: .light,
                canvas: Color(hex: 0xEEF1F5),
                canvasEnd: Color(hex: 0xF7F8FA),
                rail: Color(hex: 0xE3E8EE),
                panel: Color(hex: 0xFFFFFF),
                control: Color.black.opacity(0.055),
                controlStrong: Color.black.opacity(0.09),
                stroke: Color.black.opacity(0.10),
                accent: Color(hex: 0x087EA4),
                badge: Color(hex: 0xE9355F),
                primaryText: Color(hex: 0x171B22),
                secondaryText: Color(hex: 0x596270),
                tertiaryText: Color(hex: 0x939AA5)
            )
        case .dark:
            return ThemePalette(
                preferredColorScheme: .dark,
                canvas: Color(hex: 0x111224),
                canvasEnd: Color(hex: 0x1D1A35),
                rail: Color(hex: 0x121325),
                panel: Color(hex: 0x202136),
                control: Color.white.opacity(0.075),
                controlStrong: Color.white.opacity(0.12),
                stroke: Color.white.opacity(0.10),
                accent: Color(hex: 0x8378FF),
                badge: Color(hex: 0xFF4D7E),
                primaryText: Color(hex: 0xE9E9FF),
                secondaryText: Color(hex: 0xB7B8D8),
                tertiaryText: Color(hex: 0x77799A)
            )
        case .terra:
            return ThemePalette(
                preferredColorScheme: .dark,
                canvas: Color(hex: 0x082E3B),
                canvasEnd: Color(hex: 0x0D3B4E),
                rail: Color(hex: 0x243D34),
                panel: Color(hex: 0x104456),
                control: Color(hex: 0xE6D7C3).opacity(0.075),
                controlStrong: Color(hex: 0xE6D7C3).opacity(0.12),
                stroke: Color(hex: 0xE6D7C3).opacity(0.11),
                accent: Color(hex: 0xC85A3E),
                badge: Color(hex: 0xC85A3E),
                primaryText: Color(hex: 0xF0E4D2),
                secondaryText: Color(hex: 0xCDBFA8),
                tertiaryText: Color(hex: 0x8E967F)
            )
        case .dracula:
            return darkPalette(
                canvas: 0x282A36, rail: 0x1E1F29, panel: 0x242531,
                accent: 0xBD93F9, text: 0xF8F8F2, badge: 0xFF5555, scheme: .dark
            )
        case .nord:
            return darkPalette(
                canvas: 0x2E3440, rail: 0x242933, panel: 0x3B4252,
                accent: 0x88C0D0, text: 0xECEFF4, badge: 0xBF616A, scheme: .dark
            )
        case .gruvbox:
            return darkPalette(
                canvas: 0x282828, rail: 0x1D2021, panel: 0x32302F,
                accent: 0xB8BB26, text: 0xEBDBB2, badge: 0xFB4934, scheme: .dark
            )
        case .catppuccin:
            return darkPalette(
                canvas: 0x1E1E2E, rail: 0x181825, panel: 0x313244,
                accent: 0x89B4FA, text: 0xCDD6F4, badge: 0xF38BA8, scheme: .dark
            )
        case .solarizedDark:
            return darkPalette(
                canvas: 0x002B36, rail: 0x00212B, panel: 0x073642,
                accent: 0x268BD2, text: 0xFDF6E3, badge: 0xDC322F, scheme: .dark
            )
        case .solarizedLight:
            return ThemePalette(
                preferredColorScheme: .light,
                canvas: Color(hex: 0xFDF6E3),
                canvasEnd: Color(hex: 0xF4EED8),
                rail: Color(hex: 0xEEE8D5),
                panel: Color(hex: 0xFFFDF2),
                control: Color(hex: 0x073642).opacity(0.06),
                controlStrong: Color(hex: 0x073642).opacity(0.10),
                stroke: Color(hex: 0x073642).opacity(0.11),
                accent: Color(hex: 0x268BD2),
                badge: Color(hex: 0xDC322F),
                primaryText: Color(hex: 0x586E75),
                secondaryText: Color(hex: 0x657B83),
                tertiaryText: Color(hex: 0x93A1A1)
            )
        }
    }

    private func darkPalette(canvas: UInt32, rail: UInt32, panel: UInt32, accent: UInt32, text: UInt32, badge: UInt32, scheme: ColorScheme) -> ThemePalette {
        ThemePalette(
            preferredColorScheme: scheme,
            canvas: Color(hex: canvas),
            canvasEnd: Color(hex: canvas),
            rail: Color(hex: rail),
            panel: Color(hex: panel),
            control: Color.white.opacity(0.07),
            controlStrong: Color.white.opacity(0.11),
            stroke: Color.white.opacity(0.10),
            accent: Color(hex: accent),
            badge: Color(hex: badge),
            primaryText: Color(hex: text),
            secondaryText: Color(hex: text).opacity(0.66),
            tertiaryText: Color(hex: text).opacity(0.34)
        )
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: opacity
        )
    }
}

private struct ChatDeckPaletteKey: EnvironmentKey {
    static let defaultValue = AppTheme.dark.palette
}

extension EnvironmentValues {
    var chatDeckPalette: ThemePalette {
        get { self[ChatDeckPaletteKey.self] }
        set { self[ChatDeckPaletteKey.self] = newValue }
    }
}
