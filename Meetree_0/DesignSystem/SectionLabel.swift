import SwiftUI

// -------------------------------------------------------------
// SectionLabel: Header for Card Groups
// 13pt uppercase secondary semibold text with optional "See all" action.
// -------------------------------------------------------------

struct SectionLabel: View {
    let title: String
    var count: Int? = nil
    var seeAllAction: (() -> Void)? = nil
    
    init(_ title: String, count: Int? = nil, seeAllAction: (() -> Void)? = nil) {
        self.title = title
        self.count = count
        self.seeAllAction = seeAllAction
    }
    
    var body: some View {
        HStack {
            HStack(spacing: 6) {
                Text(title.uppercased())
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(EaseColors.textSecondary)
                
                if let count = count {
                    Text("\(count)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(EaseColors.grayBg)
                        .foregroundColor(EaseColors.grayText)
                        .clipShape(Capsule())
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(count != nil ? "\(title), \(count!) items" : title)
            
            Spacer()
            
            if let seeAllAction = seeAllAction {
                Button(action: {
                    EaseHaptics.tap()
                    seeAllAction()
                }) {
                    Text("See all")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(EaseColors.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See all \(title)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 2)
    }
}

// -------------------------------------------------------------
// SwiftUI Previews
// -------------------------------------------------------------

#Preview("SectionLabel Preview") {
    VStack(spacing: 20) {
        SectionLabel("Up Next")
        SectionLabel("Needs your attention", count: 3, seeAllAction: {})
        SectionLabel("Recent activity", seeAllAction: {})
    }
    .background(EaseColors.screenBackground)
}
