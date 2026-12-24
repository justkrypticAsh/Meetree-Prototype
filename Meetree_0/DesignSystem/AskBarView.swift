import SwiftUI

struct AskBarView: View {
    @Binding var text: String
    var isCollapsed: Bool = false
    var onExpand: () -> Void = {}
    var onSend: (String) -> Void

    @FocusState private var isFocused: Bool
    @State private var isStretchingToChat = false

    private let suggestions = [
        "Summarize today",
        "Open action items",
        "What changed?",
        "Draft follow-up"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isFocused && !isCollapsed {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { prompt in
                            Button {
                                triggerStretchTransition(with: prompt)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "sparkles")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(EaseTokens.coralDeep)
                                    Text(prompt)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EaseTokens.ink)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.7)
                                )
                                .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            HStack {
                HStack(spacing: isCollapsed ? 0 : 10) {
                    Button {
                        if isCollapsed {
                            onExpand()
                        } else {
                            triggerStretchTransition(with: text)
                        }
                    } label: {
                        MeetreeFaceAvatar(pose: .curious, size: isCollapsed ? 56 : 42)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isCollapsed ? "Expand Meetree Bot" : "Open Meetree Bot")

                    if !isCollapsed {
                        TextField("Ask Meetree anything…", text: $text)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(EaseTokens.ink)
                            .focused($isFocused)
                            .submitLabel(.send)
                            .onSubmit {
                                triggerStretchTransition(with: text)
                            }
                            .transition(.opacity)

                        Button {
                            triggerStretchTransition(with: text)
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(
                                    LinearGradient(
                                        colors: [Color(hex: 0x27252C), Color(hex: 0x111111)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .clipShape(Circle())
                                .shadow(color: Color.black.opacity(0.18), radius: 6, x: 0, y: 3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open Meetree Chat")
                        .transition(.opacity)
                    }
                }
                .padding(.leading, isCollapsed ? 0 : 8)
                .padding(.trailing, isCollapsed ? 0 : 8)
                .frame(maxWidth: isCollapsed ? 56 : .infinity, alignment: isCollapsed ? .center : .leading)
                .frame(height: 56)
                .background(.ultraThinMaterial, in: Capsule())
                .background(EaseTokens.surface.opacity(0.82), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(isCollapsed ? 0.35 : 0.60), lineWidth: 0.85)
                )
                .shadow(color: Color.black.opacity(0.12), radius: 16, x: 0, y: 6)
                .scaleEffect(x: isStretchingToChat ? 1.03 : 1.0, y: isStretchingToChat ? 1.16 : 1.0, anchor: .bottom)
                .opacity(isStretchingToChat ? 0.85 : 1.0)

                if isCollapsed {
                    Spacer(minLength: 0)
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: isCollapsed)
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: isFocused)
        .onChange(of: isCollapsed) { _, collapsed in
            if collapsed && isFocused {
                isFocused = false
            }
        }
    }

    private func triggerStretchTransition(with query: String) {
        isFocused = false
        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
            isStretchingToChat = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            isStretchingToChat = false
            onSend(query)
        }
    }
}
