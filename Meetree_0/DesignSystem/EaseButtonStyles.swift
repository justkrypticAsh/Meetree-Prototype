import SwiftUI

// -------------------------------------------------------------
// EASE Native HIG Button Styles
// Strict 44pt minimum touch targets, no gradients or glow.
// -------------------------------------------------------------

struct EasePrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    init() {}

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .background(
                Color(red: 0.067, green: 0.067, blue: 0.067)
                    .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1.0) : 0.40)
            )
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct EaseTintedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    init() {}

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(EaseColors.ink)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .background(EaseColors.surfaceMuted.opacity(isEnabled ? (configuration.isPressed ? 0.70 : 1.0) : 0.40))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct EaseCardButtonStyle: ButtonStyle {
    init() {}
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
