import SwiftUI

// -------------------------------------------------------------
// StatusChip: Capsule Status Indicator with Soft Tint & Label
// Never color alone (accessible with icon and text).
// -------------------------------------------------------------

enum StatusChipVariant {
    case blocked
    case unblocked
    case draft(reviewCount: Int? = nil)
    case ready
    case needsReview
    case selfReported
    case confirmed
    
    var title: String {
        switch self {
        case .blocked:
            return "Blocked"
        case .unblocked:
            return "Unblocked"
        case .draft(let count):
            if let count = count, count > 0 {
                return "Draft · review \(count)"
            }
            return "Draft"
        case .ready:
            return "Ready"
        case .needsReview:
            return "Needs Review"
        case .selfReported:
            return "Self-Reported"
        case .confirmed:
            return "Confirmed"
        }
    }
    
    var systemImage: String {
        switch self {
        case .blocked:
            return "exclamationmark.octagon.fill"
        case .unblocked:
            return "arrow.triangle.2.circlepath"
        case .draft:
            return "doc.badge.ellipsis"
        case .ready:
            return "checkmark.circle"
        case .needsReview:
            return "exclamationmark.triangle.fill"
        case .selfReported:
            return "person.badge.shield.checkmark"
        case .confirmed:
            return "checkmark.seal.fill"
        }
    }
    
    var bgColor: Color {
        switch self {
        case .blocked:
            return EaseColors.orangeBg
        case .unblocked:
            return EaseColors.blueBg
        case .draft:
            return EaseColors.purpleBg
        case .ready:
            return EaseColors.blueBg
        case .needsReview:
            return EaseColors.orangeBg
        case .selfReported:
            return EaseColors.grayBg
        case .confirmed:
            return EaseColors.greenBg
        }
    }
    
    var textColor: Color {
        switch self {
        case .blocked:
            return EaseColors.orangeText
        case .unblocked:
            return EaseColors.blueText
        case .draft:
            return EaseColors.purpleText
        case .ready:
            return EaseColors.blueText
        case .needsReview:
            return EaseColors.orangeText
        case .selfReported:
            return EaseColors.grayText
        case .confirmed:
            return EaseColors.greenText
        }
    }
}

struct StatusChip: View {
    let variant: StatusChipVariant
    
    init(_ variant: StatusChipVariant) {
        self.variant = variant
    }
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: variant.systemImage)
                .font(.caption2.weight(.bold))
            Text(variant.title)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(variant.bgColor)
        .foregroundColor(variant.textColor)
        .clipShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status: \(variant.title)")
    }
}

// -------------------------------------------------------------
// SwiftUI Previews
// -------------------------------------------------------------

#Preview("StatusChip All Variants") {
    VStack(spacing: 8) {
        StatusChip(.blocked)
        StatusChip(.unblocked)
        StatusChip(.draft(reviewCount: 3))
        StatusChip(.ready)
        StatusChip(.needsReview)
        StatusChip(.selfReported)
        StatusChip(.confirmed)
    }
    .padding()
    .background(EaseColors.screenBackground)
}
