import SwiftUI

struct AvatarStack: View {
    let names: [String]
    var maxVisible: Int = 3
    var size: CGFloat = 26
    var borderColor: Color = EaseColors.cardBackground

    init(names: [String], maxVisible: Int = 3, size: CGFloat = 26, borderColor: Color = EaseColors.cardBackground) {
        self.names = names
        self.maxVisible = maxVisible
        self.size = size
        self.borderColor = borderColor
    }

    init(participants: [String], borderColor: Color = Color(hex: 0x232127)) {
        self.names = participants
        self.maxVisible = 3
        self.size = 26
        self.borderColor = borderColor
    }

    private var visibleNames: [String] {
        Array(names.prefix(maxVisible))
    }

    private var overflowCount: Int {
        max(0, names.count - maxVisible)
    }

    var body: some View {
        HStack(spacing: -7) {
            ForEach(Array(visibleNames.enumerated()), id: \.offset) { index, name in
                Text(initials(for: name))
                    .font(.system(size: max(9, size * 0.39), weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(index % 2 == 1 ? EaseTokens.lilacDeep : EaseTokens.coral)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(borderColor, lineWidth: 2))
            }

            if overflowCount > 0 {
                Text("+\(overflowCount)")
                    .font(.system(size: max(9, size * 0.38), weight: .bold))
                    .foregroundStyle(EaseTokens.ink)
                    .frame(width: size, height: size)
                    .background(EaseTokens.surfaceMuted)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(borderColor, lineWidth: 2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(names.isEmpty ? "No participants" : "Participants: \(names.joined(separator: ", "))")
    }

    private func initials(for name: String) -> String {
        let parts = name.split(separator: " ")
        if let first = parts.first?.first {
            if parts.count > 1, let second = parts.last?.first {
                return "\(first)\(second)".uppercased()
            }
            return String(first).uppercased()
        }
        return "?"
    }
}
