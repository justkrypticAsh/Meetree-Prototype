import SwiftData
import SwiftUI
import UIKit

struct ChatMessageItem: Identifiable, Equatable {
    let id = UUID()
    let isUser: Bool
    let text: String
    var citations: [AskCitationDTO] = []
}

struct ChatView: View {
    @Binding var path: NavigationPath
    let initialQuery: String?

    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    @Query(sort: \ActionItemRecord.createdAt, order: .reverse) private var actionItems: [ActionItemRecord]

    @State private var messages: [ChatMessageItem] = []
    @State private var input = ""
    @State private var isAsking = false
    @State private var copiedMessageId: UUID?
    @State private var didSendInitial = false

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if messages.isEmpty {
                            BotWelcomeHero { prompt in
                                send(query: prompt)
                            }
                            .padding(.top, 12)
                        }

                        ForEach(messages) { msg in
                            if msg.isUser {
                                HStack {
                                    Spacer(minLength: 52)
                                    Text(msg.text)
                                        .font(.subheadline.weight(.medium))
                                        .lineSpacing(3.5)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)
                                        .background(EaseTokens.ink)
                                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                }
                                .id(msg.id)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 8) {
                                        MeetreeFaceAvatar(pose: .curious, size: 26)
                                        Text("Meetree")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(EaseTokens.ink)
                                    }

                                    Text(msg.text)
                                        .font(.subheadline)
                                        .lineSpacing(4)
                                        .foregroundStyle(EaseTokens.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(14)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .easeCard(cornerRadius: 18)

                                    if !msg.citations.isEmpty {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ForEach(msg.citations) { cit in
                                                Button {
                                                    if let target = meetings.first(where: { $0.id == cit.meeting_id }) {
                                                        path.append(EaseRoute.meetingMoM(target))
                                                    }
                                                } label: {
                                                    HStack(spacing: 8) {
                                                        Image(systemName: "doc.text")
                                                            .font(.caption.weight(.bold))
                                                            .foregroundStyle(EaseTokens.coralDeep)
                                                        VStack(alignment: .leading, spacing: 2) {
                                                            Text(cit.meeting_title)
                                                                .font(.caption.weight(.bold))
                                                                .foregroundStyle(EaseTokens.coralDeep)
                                                            Text("“\(cit.evidence)”")
                                                                .font(.caption2)
                                                                .italic()
                                                                .foregroundStyle(EaseTokens.inkSecondary)
                                                                .lineLimit(2)
                                                        }
                                                        Spacer()
                                                        Image(systemName: "arrow.up.right")
                                                            .font(.caption2.weight(.bold))
                                                            .foregroundStyle(EaseTokens.inkTertiary)
                                                    }
                                                    .padding(10)
                                                    .easeCard(cornerRadius: 14)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }

                                    HStack(spacing: 14) {
                                        Button {
                                            UIPasteboard.general.string = msg.text
                                            copiedMessageId = msg.id
                                            EaseHaptics.done()
                                            Task {
                                                try? await Task.sleep(for: .seconds(1.5))
                                                if copiedMessageId == msg.id { copiedMessageId = nil }
                                            }
                                        } label: {
                                            Label(
                                                copiedMessageId == msg.id ? "Copied" : "Copy",
                                                systemImage: copiedMessageId == msg.id ? "checkmark" : "doc.on.doc"
                                            )
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(copiedMessageId == msg.id ? EaseTokens.green : EaseTokens.inkSecondary)
                                        }
                                        .buttonStyle(.plain)

                                        Spacer()
                                    }
                                    .padding(.horizontal, 4)
                                }
                                .id(msg.id)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }

                        if isAsking {
                            HStack(spacing: 10) {
                                MeetreeMascotView(pose: .thinking, size: 34, style: .float)
                                Text("Searching your connected meetings…")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(EaseTokens.inkSecondary)
                                Spacer()
                            }
                            .padding(12)
                            .easeCard(cornerRadius: 16)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation(EaseTokens.springAnimation) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    TextField("Message Meetree…", text: $input, axis: .vertical)
                        .font(.subheadline)
                        .foregroundStyle(EaseTokens.ink)
                        .lineLimit(1...4)
                        .submitLabel(.send)
                        .onSubmit { send(query: input) }

                    Button {
                        send(query: input)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(
                                input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAsking
                                    ? EaseTokens.inkSecondary.opacity(0.35)
                                    : EaseTokens.coral
                            )
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAsking)
                    .accessibilityLabel("Send message")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(EaseTokens.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(EaseTokens.border, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 4)

                Text("Meetree AI can make mistakes. Verify important meeting notes.")
                    .font(.caption2)
                    .foregroundStyle(EaseTokens.inkSecondary.opacity(0.8))
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
        .navigationTitle("Meetree Bot")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation(EaseTokens.springAnimation) {
                        messages.removeAll()
                    }
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(EaseTokens.ink)
                }
                .accessibilityLabel("New Chat")
            }
        }
        .onAppear {
            if !didSendInitial, let q = initialQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
                didSendInitial = true
                send(query: q)
            }
        }
    }

    private func send(query rawQuery: String) {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isAsking else { return }
        input = ""
        EaseHaptics.tap()

        withAnimation(EaseTokens.springAnimation) {
            messages.append(ChatMessageItem(isUser: true, text: q))
        }

        let low = q.lowercased()
        let completed = meetings
            .filter { $0.processingStatus == "completed" }
            .sorted { $0.createdAt > $1.createdAt }

        if completed.isEmpty {
            let openTasks = actionItems.filter(\.isOpen)
            let reply: String
            if (low.contains("action") || low.contains("task")) && !openTasks.isEmpty {
                reply = "You have \(openTasks.count) open action item(s):\n" + openTasks.prefix(5).map { "• \($0.text)" }.joined(separator: "\n")
            } else {
                reply = "No completed meetings yet. Tap Record on the home screen to capture your first meeting—I'll turn it into notes, decisions, and tasks you can ask about."
            }
            withAnimation(EaseTokens.springAnimation) {
                messages.append(ChatMessageItem(isUser: false, text: reply))
            }
            return
        }

        isAsking = true
        let contextDTOs = completed.prefix(15).map { m in
            AskMeetingContextDTO(
                meeting_id: m.id,
                meeting_title: m.title,
                created_at: ISO8601DateFormatter().string(from: m.createdAt),
                summary: m.summary,
                key_points: m.keyPoints,
                decisions: m.decisions,
                open_questions: m.openQuestions,
                action_items: m.actionItems.map {
                    ActionItemDTO(text: $0.text, evidence: $0.evidence, time_ms: $0.timeMs, status: $0.status, uncertain: $0.uncertain)
                }
            )
        }

        Task {
            do {
                let ans = try await BackendClient.shared.askMeetings(
                    question: q,
                    groupBrief: nil,
                    meetings: contextDTOs
                )
                withAnimation(EaseTokens.springAnimation) {
                    messages.append(ChatMessageItem(isUser: false, text: ans.answer, citations: ans.citations))
                }
            } catch {
                withAnimation(EaseTokens.springAnimation) {
                    messages.append(ChatMessageItem(isUser: false, text: "Couldn't reach the server: \(error.localizedDescription)"))
                }
            }
            isAsking = false
        }
    }
}

private struct BotWelcomeHero: View {
    let onSelectPrompt: (String) -> Void

    private let prompts: [(icon: String, title: String, subtitle: String, query: String)] = [
        ("sparkles", "Summarize latest meeting", "Key takeaways & decisions", "Summarize my latest meeting"),
        ("checklist", "Pending action items", "Check what's open", "Show open action items"),
        ("checkmark.seal", "Recent decisions", "Key choices across meetings", "What decisions were made recently?"),
        ("arrow.triangle.branch", "What changed?", "Updates & follow-ups", "What changed across my recent meetings?")
    ]

    var body: some View {
        VStack(spacing: 16) {
            MeetreeMascotView(pose: .happy, size: 84, style: .float, auraColor: EaseTokens.coral)

            VStack(spacing: 4) {
                Text("How can I help today?")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(EaseTokens.ink)
                Text("Ask about your meetings, decisions, or action items")
                    .font(.caption)
                    .foregroundStyle(EaseTokens.inkSecondary)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(prompts, id: \.title) { item in
                    Button {
                        onSelectPrompt(item.query)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: item.icon)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EaseTokens.coralDeep)
                                .frame(width: 26, height: 26)
                                .background(EaseTokens.coralSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            Text(item.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(EaseTokens.ink)
                                .lineLimit(1)

                            Text(item.subtitle)
                                .font(.caption2)
                                .foregroundStyle(EaseTokens.inkSecondary)
                                .lineLimit(1)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .easeCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.bottom, 6)
    }
}
