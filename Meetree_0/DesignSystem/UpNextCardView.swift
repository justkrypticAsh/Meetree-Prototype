import EventKit
import SwiftUI

struct UpNextCardView: View {
    let event: EKEvent
    let linkedGroupName: String?
    let participants: [ParticipantContact]
    let onReminder: () -> Void
    let onStart: () -> Void

    @State private var isExpanded = false

    private var trimmedLocation: String {
        (event.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var agendaLines: [String] {
        let notes = (event.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !notes.isEmpty else { return [] }
        return notes
            .components(separatedBy: CharacterSet(charactersIn: "\n•;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Meetree Meeting Participants:") && !$0.hasPrefix("EASE Meeting Participants:") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(EaseTokens.coral)
                        Text(event.startDate.formatted(date: .omitted, time: .shortened))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(EaseTokens.coral.opacity(0.38), lineWidth: 0.75)
                    )

                    Text(linkedGroupName != nil ? "Linked Meeting" : "Standalone")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.10))
                        .clipShape(Capsule())

                    Spacer()
                }
                .padding(.bottom, 14)

                Text(event.title ?? "Upcoming Meeting")
                    .font(.title3.weight(.bold))
                    .tracking(-0.4)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)

                if let linkedGroupName {
                    Text("Linked to \(linkedGroupName)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .padding(.top, 4)
                }

                Spacer(minLength: 16)

                HStack(alignment: .center) {
                    HStack(spacing: 8) {
                        if !participants.isEmpty {
                            AvatarStack(participants: participants.map(\.name), borderColor: Color(hex: 0x3D1528))
                            Text("+\(participants.count) \(participants.count == 1 ? "Member" : "Members")")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.84))
                        } else {
                            Text(event.startDate.formatted(date: .abbreviated, time: .omitted))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.white.opacity(0.78))
                        }
                    }

                    Spacer()

                    Button(action: onStart) {
                        Text("Start")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(EaseTokens.ink)
                            .padding(.horizontal, 18)
                            .frame(height: 36)
                            .background(Color.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if !trimmedLocation.isEmpty {
                    HStack(spacing: 7) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(EaseTokens.coral)

                        Text(trimmedLocation)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                    )
                    .padding(.top, 10)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onStart)

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Rectangle()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 0.75)
                        .padding(.top, 12)

                    Text("Agenda")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.white.opacity(0.56))
                        .padding(.top, 2)

                    if agendaLines.isEmpty {
                        Text("No agenda points added yet.")
                            .font(.footnote)
                            .foregroundStyle(Color.white.opacity(0.65))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(agendaLines.enumerated()), id: \.offset) { _, point in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(EaseTokens.coral)
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 6)

                                    Text(point)
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(Color.white.opacity(0.90))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Button {
                withAnimation(EaseTokens.springAnimation) {
                    isExpanded.toggle()
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.white.opacity(0.68))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .padding(.top, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? "Hide agenda" : "Show agenda")
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .topTrailing) {
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0x450C26), location: 0.0),
                        .init(color: Color(hex: 0x52122F), location: 0.50),
                        .init(color: Color(hex: 0x5E1738), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 18)
                    .frame(width: 112, height: 112)
                    .offset(x: 34, y: -34)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: EaseTokens.radiusUpNext, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: EaseTokens.radiusUpNext, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
        )
        .shadow(color: Color(hex: 0x2B0C1B, alpha: 0.16), radius: 14, x: 0, y: 7)
        .contextMenu {
            Button(action: onStart) {
                Label("Start Recording", systemImage: "mic.fill")
            }
            Button(action: onReminder) {
                Label("Set Reminder", systemImage: "bell")
            }
        }
    }
}
