import SwiftUI

// -------------------------------------------------------------
// EaseCard, Inset Group & Warm Editorial Ambient Canvas
// -------------------------------------------------------------

struct EaseCard<Content: View>: View {
    private let content: Content
    private let action: (() -> Void)?
    private let tint: Color?
    private let backgroundImage: String?
    private let darkOverlay: Bool

    init(
        tint: Color? = nil,
        backgroundImage: String? = nil,
        darkOverlay: Bool = false,
        action: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.tint = tint
        self.backgroundImage = backgroundImage
        self.darkOverlay = darkOverlay
        self.action = action
        self.content = content()
    }

    var body: some View {
        if let action {
            Button {
                EaseHaptics.tap()
                action()
            } label: {
                cardBody
            }
            .buttonStyle(EaseCardButtonStyle())
        } else {
            cardBody
        }
    }

    private var cardBody: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .frame(minHeight: 44)
            .background {
                ZStack {
                    if darkOverlay {
                        LinearGradient(
                            colors: [
                                EaseColors.smokedSlateTop,
                                EaseColors.smokedSlateMid,
                                EaseColors.smokedSlateBottom,
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    } else {
                        EaseColors.cardBackground
                    }

                    if let backgroundImage {
                        GeometryReader { geo in
                            Image(backgroundImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .opacity(darkOverlay ? 0.16 : 0.04)
                        }
                    }

                    if darkOverlay {
                        RadialGradient(
                            colors: [EaseColors.coral.opacity(0.24), Color.clear],
                            center: .topTrailing,
                            startRadius: 8,
                            endRadius: 180
                        )
                    } else if let tint, tint != EaseColors.ink {
                        LinearGradient(
                            colors: [tint.opacity(0.05), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        darkOverlay ? Color.white.opacity(0.14) : EaseColors.hairlineBorder,
                        lineWidth: darkOverlay ? 0.6 : 1.0
                    )
            )
            .shadow(
                color: Color.black.opacity(darkOverlay ? 0.14 : 0.04),
                radius: darkOverlay ? 14 : 8,
                x: 0,
                y: darkOverlay ? 8 : 2
            )
    }
}

struct EaseAmbientBackground: View {
    var body: some View {
        AmbientCanvas()
    }
}

struct EaseAnimatedEntrance: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion || appeared ? 1 : 0)
            .offset(y: reduceMotion || appeared ? 0 : 12)
            .animation(
                reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.84).delay(Double(min(index, 8)) * 0.045),
                value: appeared
            )
            .onAppear {
                appeared = true
            }
    }
}

extension View {
    func easeEntrance(index: Int = 0) -> some View {
        modifier(EaseAnimatedEntrance(index: index))
    }
}

struct EaseBadgePill: View {
    let text: String
    var icon: String? = nil
    var tint: Color = EaseColors.coralDeep
    var background: Color? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(background ?? tint.opacity(0.14))
        .foregroundStyle(tint)
        .clipShape(Capsule())
    }
}

#if DEBUG
#Preview("EaseCard & Ambient") {
    ZStack {
        EaseAmbientBackground()
        VStack(spacing: 16) {
            EaseCard(tint: EaseColors.coral) {
                VStack(alignment: .leading, spacing: 6) {
                    EaseBadgePill(text: "Connected", icon: "link")
                    Text("Warm Ivory Card")
                        .font(.headline)
                }
            }
            EaseCard(tint: EaseColors.coral, darkOverlay: true) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Smoked Slate Hero Card")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Used for Up Next & highlights")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .padding()
    }
}
#endif
