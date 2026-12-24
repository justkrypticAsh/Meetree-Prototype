import SwiftUI

// -------------------------------------------------------------
// CardStack: Vertical Stack of EaseCards
// 12pt vertical spacing, 16pt side margins. Every item is its own card.
// -------------------------------------------------------------

struct CardStack<Content: View>: View {
    private let content: Content
    
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        LazyVStack(spacing: 12) {
            content
        }
        .padding(.horizontal, 16)
    }
}

// -------------------------------------------------------------
// SwiftUI Previews
// -------------------------------------------------------------

#Preview("CardStack - Standard Layout") {
    ScrollView {
        CardStack {
            EaseCard {
                Text("Card 1 in Stack")
                    .font(.body)
            }
            EaseCard {
                Text("Card 2 in Stack")
                    .font(.body)
            }
            EaseCard {
                Text("Card 3 in Stack")
                    .font(.body)
            }
        }
        .padding(.vertical, 16)
    }
    .background(EaseColors.screenBackground)
}
