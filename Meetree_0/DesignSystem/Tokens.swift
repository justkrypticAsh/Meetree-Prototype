import SwiftUI

enum EaseTokens {
    // MARK: - Editorial Light Palette
    static let bg = Color(hex: 0xF8F8F6)
    static let surface = Color(hex: 0xFFFFFF)
    static let surfaceMuted = Color(hex: 0xEFECE6)
    static let surfaceSubtle = Color(hex: 0xFAF9F6)

    static let ink = Color(hex: 0x111111)
    static let inkSecondary = Color(hex: 0x686864)
    static let inkTertiary = Color(hex: 0x9A9A95)
    static let border = Color(hex: 0x111111, alpha: 0.08)

    // MARK: - Brand Accents
    static let coral = Color(hex: 0xFF6B35)
    static let coralDeep = Color(hex: 0xE8501C)
    static let coralSoft = Color(hex: 0xFFF0EA)

    static let lilac = Color(hex: 0xEBD4FA)
    static let lilacDeep = Color(hex: 0x9A55CF)
    static let lilacSoft = Color(hex: 0xF4E9FC)

    // MARK: - Semantic
    static let green = Color(hex: 0x16A34A)
    static let greenSoft = Color(hex: 0xECFDF5)
    static let amber = Color(hex: 0xD97706)
    static let amberSoft = Color(hex: 0xFFFBEB)
    static let red = Color(hex: 0xDC2626)
    static let redSoft = Color(hex: 0xFEF2F2)

    // MARK: - Gradients
    static let coralBentoGradient = LinearGradient(
        colors: [Color(hex: 0xFF7D48), Color(hex: 0xFF622B), Color(hex: 0xEE4F1A)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let coralDeckGradient = LinearGradient(
        colors: [Color(hex: 0xFF7D48), Color(hex: 0xEE501B)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let lilacGradient = LinearGradient(
        colors: [Color(hex: 0xF3E2FF), Color(hex: 0xE7C9FA)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let lilacDeckGradient = LinearGradient(
        colors: [Color(hex: 0xF3E2FF), Color(hex: 0xE3C4FA)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let smokedSlateGradient = LinearGradient(
        colors: [Color(hex: 0x333038), Color(hex: 0x232127), Color(hex: 0x1C1B20)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let plumHeroGradient = LinearGradient(
        stops: [
            .init(color: Color(hex: 0x450C26), location: 0.0),
            .init(color: Color(hex: 0x52122F), location: 0.55),
            .init(color: Color(hex: 0x5E1738), location: 1.0)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let smokedInkDeckGradient = LinearGradient(
        colors: [Color(hex: 0x2C2A32), Color(hex: 0x16151A)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let smokedPillGradient = LinearGradient(
        colors: [Color(hex: 0x27252C), Color(hex: 0x141317)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let canvasWashGradient = LinearGradient(
        stops: [
            .init(color: Color(hex: 0xFDFCFB), location: 0.0),
            .init(color: Color(hex: 0xF7F6F2), location: 0.55),
            .init(color: Color(hex: 0xF2F0EA), location: 1.0)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    // MARK: - Radii
    static let radiusCard: CGFloat = 20
    static let radiusUpNext: CGFloat = 26
    static let radiusBento: CGFloat = 28
    static let radiusDeck: CGFloat = 28

    // MARK: - Motion
    static let springAnimation = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.34)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct EaseCardModifier: ViewModifier {
    var cornerRadius: CGFloat = EaseTokens.radiusCard

    func body(content: Content) -> some View {
        content
            .background(EaseTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(EaseTokens.border, lineWidth: 1)
            )
            .shadow(color: Color(hex: 0x111111, alpha: 0.04), radius: 10, x: 0, y: 2)
    }
}

extension View {
    func easeCard(cornerRadius: CGFloat = EaseTokens.radiusCard) -> some View {
        modifier(EaseCardModifier(cornerRadius: cornerRadius))
    }
}
