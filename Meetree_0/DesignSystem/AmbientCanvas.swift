import SwiftUI

struct AmbientCanvas: View {
    var body: some View {
        ZStack {
            EaseTokens.canvasWashGradient

            RadialGradient(
                colors: [Color(hex: 0xFF6B35, alpha: 0.11), .clear],
                center: UnitPoint(x: 0.12, y: 0.04),
                startRadius: 0,
                endRadius: 240
            )

            RadialGradient(
                colors: [Color(hex: 0xD8B0F8, alpha: 0.22), .clear],
                center: UnitPoint(x: 0.92, y: 0.10),
                startRadius: 0,
                endRadius: 250
            )
        }
        .ignoresSafeArea()
    }
}

struct EaseChip: View {
    enum Style {
        case muted
        case coral
        case lilac
        case green
        case amber
        case custom(bg: Color, fg: Color)
    }

    let text: String
    var style: Style = .muted

    private var colors: (bg: Color, fg: Color) {
        switch style {
        case .muted:
            return (EaseTokens.surfaceMuted, EaseTokens.inkSecondary)
        case .coral:
            return (EaseTokens.coralSoft, EaseTokens.coralDeep)
        case .lilac:
            return (EaseTokens.lilacSoft, EaseTokens.lilacDeep)
        case .green:
            return (EaseTokens.greenSoft, EaseTokens.green)
        case .amber:
            return (EaseTokens.amberSoft, EaseTokens.amber)
        case let .custom(bg, fg):
            return (bg, fg)
        }
    }

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(colors.fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(colors.bg)
            .clipShape(Capsule())
    }
}

struct SectionHeaderRow: View {
    let title: String
    var trailingText: String?
    var trailingColor: Color = EaseTokens.inkSecondary
    var actionTitle: String?
    var showsChevron: Bool = false
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            if let action, actionTitle == nil, showsChevron {
                Button(action: action) {
                    HStack(spacing: 4) {
                        Text(title)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.footnote.weight(.bold))
                    .tracking(0.5)
                    .foregroundStyle(EaseTokens.inkSecondary)
                }
                .buttonStyle(.plain)

                Spacer()
            } else {
                Text(title)
                    .font(.footnote.weight(.bold))
                    .tracking(0.5)
                    .foregroundStyle(EaseTokens.inkSecondary)

                Spacer()

                if let action {
                    Button(action: action) {
                        HStack(spacing: 4) {
                            if let actionTitle {
                                Text(actionTitle)
                            }
                            if showsChevron || actionTitle == nil {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(EaseTokens.coralDeep)
                    }
                    .buttonStyle(.plain)
                } else if let trailingText {
                    Text(trailingText)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(trailingColor)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 10)
    }
}

struct AppleCalendarLogoBadge: View {
    var size: CGFloat = 34
    var dueLabel: String? = nil

    private var targetDate: Date {
        let cal = Calendar.current
        switch dueLabel {
        case "Due tomorrow":
            return cal.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        case "Due this week":
            return cal.date(byAdding: .day, value: 3, to: Date()) ?? Date()
        case "Overdue":
            return cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        default:
            return Date()
        }
    }

    private var dayNumber: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "d"
        return fmt.string(from: targetDate)
    }

    var body: some View {
        let cornerRadius = size * (10.0 / 34.0)
        let headerHeight = size * (10.0 / 34.0)
        let fontSize = size * (14.0 / 34.0)

        VStack(spacing: 0) {
            Color(hex: 0xFF3B30)
                .frame(height: headerHeight)
            ZStack {
                Color.white
                Text(dayNumber)
                    .font(.system(size: fontSize, weight: .bold).monospacedDigit())
                    .foregroundStyle(Color(hex: 0x1C1C1E))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.black.opacity(0.12), lineWidth: 0.7)
        )
    }
}
