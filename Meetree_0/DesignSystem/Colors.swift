import SwiftUI

// -------------------------------------------------------------
// Meetree Editorial Light Palette (Matches EaseTokens 1:1)
// -------------------------------------------------------------

enum EaseColors {
    // Screen & Card Surfaces
    public static var screenBackground: Color { EaseTokens.bg }
    public static var cardBackground: Color { EaseTokens.surface }
    public static var tertiaryCardBackground: Color { EaseTokens.surfaceMuted }
    public static var surfaceMuted: Color { EaseTokens.surfaceMuted }
    public static var surfaceSubtle: Color { EaseTokens.surfaceSubtle }
    public static var hairlineBorder: Color { EaseTokens.border }

    // Semantic Ink Colors
    public static var ink: Color { EaseTokens.ink }
    public static var inkSecondary: Color { EaseTokens.inkSecondary }
    public static var inkTertiary: Color { EaseTokens.inkTertiary }
    public static var textPrimary: Color { EaseTokens.ink }
    public static var textSecondary: Color { EaseTokens.inkSecondary }

    // Brand Coral & Lilac
    public static var accent: Color { EaseTokens.coral }
    public static var coral: Color { EaseTokens.coral }
    public static var coralDeep: Color { EaseTokens.coralDeep }
    public static var coralSoft: Color { EaseTokens.coralSoft }

    public static var lilac: Color { EaseTokens.lilac }
    public static var lilacLight: Color { Color(hex: 0xF3E2FF) }
    public static var lilacMedium: Color { Color(hex: 0xE7C9FA) }
    public static var lilacDeep: Color { EaseTokens.lilacDeep }
    public static var lilacSoft: Color { EaseTokens.lilacSoft }

    // Smoked Slate Tokens
    public static var smokedSlateTop: Color { Color(hex: 0x333038) }
    public static var smokedSlateMid: Color { Color(hex: 0x232127) }
    public static var smokedSlateBottom: Color { Color(hex: 0x1C1B20) }

    // Compatibility Aliases
    public static var cobalt: Color { EaseTokens.lilacDeep }
    public static var ocean: Color { EaseTokens.coral }
    public static var deepNavy: Color { Color(hex: 0x1B191F) }
    public static var sky: Color { EaseTokens.lilac }
    public static var slate: Color { EaseTokens.inkSecondary }

    // Semantic Status Tints
    public static var emerald: Color { EaseTokens.green }
    public static var emeraldSoft: Color { EaseTokens.greenSoft }
    public static var amber: Color { EaseTokens.amber }
    public static var amberSoft: Color { EaseTokens.amberSoft }
    public static var crimson: Color { EaseTokens.red }
    public static var crimsonSoft: Color { EaseTokens.redSoft }

    public static var orangeBg: Color { EaseTokens.coralSoft }
    public static var orangeText: Color { EaseTokens.coralDeep }
    public static var greenBg: Color { EaseTokens.greenSoft }
    public static var greenText: Color { EaseTokens.green }
    public static var purpleBg: Color { EaseTokens.lilacSoft }
    public static var purpleText: Color { EaseTokens.lilacDeep }
    public static var blueBg: Color { EaseTokens.surfaceMuted }
    public static var blueText: Color { EaseTokens.ink }
    public static var grayBg: Color { EaseTokens.surfaceMuted }
    public static var grayText: Color { EaseTokens.inkSecondary }
}
