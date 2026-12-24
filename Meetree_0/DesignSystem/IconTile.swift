import SwiftUI

// -------------------------------------------------------------
// IconTile: Compact Rounded-Square Tinted Icon Badge (.set-ic)
// -------------------------------------------------------------

enum IconTileTheme {
    case coral
    case purple
    case orange
    case green
    case blue
    case gray

    var bg: Color {
        switch self {
        case .coral:  return EaseColors.coralSoft
        case .purple: return EaseColors.lilacSoft
        case .orange: return EaseColors.amberSoft
        case .green:  return EaseColors.emeraldSoft
        case .blue, .gray: return EaseColors.surfaceMuted
        }
    }

    var tint: Color {
        switch self {
        case .coral:  return EaseColors.coralDeep
        case .purple: return EaseColors.lilacDeep
        case .orange: return EaseColors.amber
        case .green:  return EaseColors.emerald
        case .blue, .gray: return EaseColors.ink
        }
    }
}

struct IconTile: View {
    let systemImage: String
    let theme: IconTileTheme

    init(_ systemImage: String, theme: IconTileTheme = .coral) {
        self.systemImage = systemImage
        self.theme = theme
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.bg)
                .frame(width: 36, height: 36)

            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.tint)
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("IconTile Variants") {
    HStack(spacing: 12) {
        IconTile("mic.fill", theme: .blue)
        IconTile("folder.fill", theme: .purple)
        IconTile("calendar", theme: .orange)
        IconTile("checkmark.circle.fill", theme: .green)
        IconTile("gearshape.fill", theme: .gray)
    }
    .padding()
    .background(EaseColors.screenBackground)
}
#endif
