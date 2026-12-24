import SwiftUI

enum MeetreePose: String, Sendable {
    case happy = "MeetreeHappy"
    case thinking = "MeetreeThinking"
    case pointing = "MeetreePointing"
    case analyzing = "MeetreeAnalyzing"
    case empty = "MeetreeEmpty"
    case checklist = "MeetreeChecklist"
    case curious = "MeetreeCurious"
    case mic = "MeetreeMic"
    case present = "MeetreePresent"
    case idle = "MeetreeIdle"
    case paused = "MeetreePaused"
    case speaking = "MeetreeSpeaking"
    case inspect = "MeetreeInspect"
    case checklistNew = "MeetreeChecklistNew"
}

struct MeetreeMascotView: View {
    enum AnimationStyle {
        case float
        case bounce
        case inspect
        case peek
    }

    let pose: MeetreePose
    var size: CGFloat = 72
    var style: AnimationStyle = .float
    var auraColor: Color? = nil

    @State private var animate = false

    var body: some View {
        ZStack {
            if let auraColor {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [auraColor.opacity(0.24), auraColor.opacity(0.06), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: size * 0.65
                        )
                    )
                    .frame(width: size * 1.25, height: size * 1.25)
                    .scaleEffect(animate ? 1.07 : 0.94)
            }

            Image(pose.rawValue)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .offset(y: yOffset)
                .rotationEffect(.degrees(rotationDegrees))
                .scaleEffect(scaleAmount)
        }
        .onAppear {
            withAnimation(animationCurve) {
                animate = true
            }
        }
        .accessibilityHidden(true)
    }

    private var yOffset: CGFloat {
        switch style {
        case .float: return animate ? -4 : 2
        case .bounce: return animate ? -7 : 1
        case .inspect: return animate ? -3 : 2
        case .peek: return animate ? -2 : 1
        }
    }

    private var rotationDegrees: Double {
        switch style {
        case .float: return animate ? 2 : -2
        case .bounce: return animate ? -2.5 : 2.5
        case .inspect: return animate ? 5 : -5
        case .peek: return animate ? 1.5 : -1.5
        }
    }

    private var scaleAmount: CGFloat {
        switch style {
        case .float: return animate ? 1.03 : 0.98
        case .bounce: return animate ? 1.06 : 0.96
        case .inspect: return animate ? 1.04 : 0.97
        case .peek: return animate ? 1.02 : 0.98
        }
    }

    private var animationCurve: Animation {
        switch style {
        case .float:
            return .easeInOut(duration: 2.2).repeatForever(autoreverses: true)
        case .bounce:
            return .easeInOut(duration: 1.1).repeatForever(autoreverses: true)
        case .inspect:
            return .easeInOut(duration: 1.6).repeatForever(autoreverses: true)
        case .peek:
            return .easeInOut(duration: 2.6).repeatForever(autoreverses: true)
        }
    }
}

struct MeetreeFaceAvatar: View {
    var pose: MeetreePose = .curious
    var size: CGFloat = 36

    @State private var gentleTilt = false

    var body: some View {
        Image(pose.rawValue)
            .resizable()
            .scaledToFit()
            .frame(width: size * 1.24, height: size * 1.24)
            .offset(y: size * 0.03)
            .rotationEffect(.degrees(gentleTilt ? 2.5 : -2.5))
            .frame(width: size, height: size)
            .background(EaseTokens.coralSoft.opacity(0.75))
            .clipShape(Circle())
            .onAppear {
                withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                    gentleTilt = true
                }
            }
            .accessibilityHidden(true)
    }
}

struct MeetreeSpeakingBotView: View {
    let isPaused: Bool
    var size: CGFloat = 152

    @State private var subtleBreath = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            (isPaused ? EaseTokens.amber : EaseTokens.coral).opacity(0.18),
                            (isPaused ? EaseTokens.amber : EaseTokens.coral).opacity(0.04),
                            .clear
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: size * 0.66
                    )
                )
                .frame(width: size * 1.24, height: size * 1.24)
                .scaleEffect(isPaused ? 0.96 : (subtleBreath ? 1.02 : 0.98))

            Image(isPaused ? MeetreePose.paused.rawValue : MeetreePose.speaking.rawValue)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .scaleEffect(isPaused ? 1.0 : (subtleBreath ? 1.015 : 0.985))
                .animation(.easeInOut(duration: 0.22), value: isPaused)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                subtleBreath = true
            }
        }
        .accessibilityHidden(true)
    }
}

struct MeetreeAnalyzingBotView: View {
    let progress: Double
    var size: CGFloat = 128

    private var isSecondStage: Bool {
        progress >= 0.5
    }

    var body: some View {
        Image(isSecondStage ? MeetreePose.checklistNew.rawValue : MeetreePose.inspect.rawValue)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .id(isSecondStage ? "checklist" : "inspect")
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
            .animation(.easeInOut(duration: 0.2), value: isSecondStage)
            .accessibilityHidden(true)
    }
}
