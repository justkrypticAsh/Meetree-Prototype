import SwiftUI

struct LaunchSplashView: View {
    var onFinished: () -> Void

    @State private var ringExpanded = false
    @State private var logoVisible = false
    @State private var canopySway = false
    @State private var titleVisible = false
    @State private var taglineVisible = false
    @State private var hasCompleted = false

    var body: some View {
        ZStack {
            AmbientCanvas()

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    // Expanding breathing ambient rings
                    Circle()
                        .stroke(EaseTokens.coral.opacity(0.14), lineWidth: 1.4)
                        .frame(width: 240, height: 240)
                        .scaleEffect(ringExpanded ? 1.18 : 0.72)
                        .opacity(logoVisible ? (ringExpanded ? 0.55 : 0.9) : 0)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    EaseTokens.coral.opacity(0.22),
                                    EaseTokens.lilac.opacity(0.26),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 12,
                                endRadius: 145
                            )
                        )
                        .frame(width: 270, height: 270)
                        .scaleEffect(canopySway ? 1.07 : 0.94)
                        .opacity(logoVisible ? 1 : 0)

                    Image("MeetreeTreeIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 176, height: 192)
                        .scaleEffect(logoVisible ? (canopySway ? 1.03 : 0.99) : 0.52)
                        .rotationEffect(.degrees(logoVisible ? (canopySway ? 2.4 : -2.4) : -7.0))
                        .offset(y: logoVisible ? (canopySway ? -5 : 3) : 22)
                        .opacity(logoVisible ? 1 : 0)
                        .shadow(color: EaseTokens.coral.opacity(0.20), radius: 22, x: 0, y: 12)
                }
                .padding(.bottom, 24)

                VStack(spacing: 8) {
                    Text("Meetree")
                        .font(.system(size: 42, weight: .heavy))
                        .tracking(titleVisible ? -1.4 : 2.5)
                        .foregroundStyle(EaseTokens.ink)
                        .scaleEffect(titleVisible ? 1.0 : 0.90)
                        .offset(y: titleVisible ? 0 : 16)
                        .opacity(titleVisible ? 1 : 0)

                    Text("Meetings That Remember")
                        .font(.title3.weight(.medium))
                        .tracking(-0.2)
                        .foregroundStyle(EaseTokens.inkSecondary)
                        .offset(y: taglineVisible ? 0 : 10)
                        .opacity(taglineVisible ? 1 : 0)
                }

                Spacer()
                Spacer()
            }
            .padding(.horizontal, 28)
        }
        .task {
            withAnimation(.spring(response: 0.95, dampingFraction: 0.68)) {
                logoVisible = true
            }
            withAnimation(.easeOut(duration: 1.5).delay(0.15)) {
                ringExpanded = true
            }
            withAnimation(.easeInOut(duration: 1.45).repeatForever(autoreverses: true).delay(0.7)) {
                canopySway = true
            }
            withAnimation(.spring(response: 0.72, dampingFraction: 0.80).delay(0.90)) {
                titleVisible = true
            }
            withAnimation(.easeOut(duration: 0.65).delay(1.45)) {
                taglineVisible = true
            }

            // Hold animated launch sequence for at least 3.15 seconds
            try? await Task.sleep(for: .milliseconds(3150))
            guard !Task.isCancelled, !hasCompleted else { return }
            hasCompleted = true
            withAnimation(.easeInOut(duration: 0.42)) {
                onFinished()
            }
        }
    }
}

#Preview {
    LaunchSplashView {}
}
