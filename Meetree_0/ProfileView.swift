import AppIntents
import SwiftData
import SwiftUI

struct ProfileView: View {
    @StateObject private var ek = EventKitService.shared
    @StateObject private var watch = WatchConnectivityManager.shared

    @State private var displayName: String = AppSettings.userDisplayName
    @State private var userRole: String = AppSettings.userRole
    @State private var email: String = AppSettings.userEmail
    @State private var siriEnabled: Bool = AppSettings.siriEnabled
    @State private var calendarSyncEnabled: Bool = true
    @State private var showEditProfile = false
    @State private var syncBanner: String?

    var embeddedInStack: Bool = false
    var onOpenWatch: (() -> Void)? = nil
    var onOpenShortcuts: (() -> Void)? = nil
    var onOpenSettings: (() -> Void)? = nil
    var onOpenSharedLinks: (() -> Void)? = nil

    private var shownName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Meetree User" : trimmed
    }

    var body: some View {
        if embeddedInStack {
            profileContent
        } else {
            NavigationStack {
                profileContent
            }
        }
    }

    private var profileContent: some View {
        GeometryReader { geo in
            let heroHeight = geo.size.height * 0.50

            ZStack(alignment: .top) {
                EaseTokens.bg.ignoresSafeArea()

                // Fixed 50% Human Portrait Hero behind the draggable sheet
                Image("ProfileAvatar")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: heroHeight, alignment: .center)
                    .clipped()
                    .ignoresSafeArea(edges: .top)

                // Draggable Sheet gliding smoothly over the portrait
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: max(heroHeight - 36, 260))

                        VStack(alignment: .leading, spacing: 0) {
                            // Drag Handle Indicator
                            HStack {
                                Spacer()
                                Capsule()
                                    .fill(Color.black.opacity(0.16))
                                    .frame(width: 40, height: 5)
                                Spacer()
                            }
                            .padding(.top, 10)
                            .padding(.bottom, 14)

                            // Identity Card
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(shownName)
                                        .font(.title.weight(.heavy))
                                        .tracking(-0.7)
                                        .foregroundStyle(EaseTokens.ink)

                                    Text(userRole)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(EaseTokens.inkSecondary)

                                    Label(email, systemImage: "envelope.fill")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(EaseTokens.inkSecondary.opacity(0.9))
                                        .padding(.top, 2)
                                }

                                Spacer(minLength: 8)

                                HStack(spacing: 5) {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text("Pro")
                                        .font(.caption.weight(.bold))
                                }
                                .foregroundStyle(EaseTokens.coralDeep)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(EaseTokens.coralSoft)
                                .clipShape(Capsule())
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .easeCard(cornerRadius: 22)
                            .padding(.bottom, 22)

                            if let syncBanner {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(EaseTokens.green)
                                    Text(syncBanner)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EaseTokens.ink)
                                    Spacer()
                                }
                                .padding(12)
                                .easeCard(cornerRadius: 16)
                                .padding(.bottom, 16)
                            }

                            // Apple Ecosystem Section
                            SectionHeaderRow(title: "Apple Ecosystem")

                            VStack(spacing: 0) {
                                // 1. Apple Watch
                                rowButton {
                                    onOpenWatch?()
                                } destination: {
                                    WatchRemoteCompanionView()
                                } label: {
                                    HStack(spacing: 12) {
                                        AppleWatchLogoBadge()

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Apple Watch")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(EaseTokens.ink)
                                            Text(watch.isWatchReachable ? "Connected · Wrist capture ready" : (AppSettings.watchPaired ? "Paired · Wrist capture ready" : "Not paired"))
                                                .font(.caption)
                                                .foregroundStyle(AppSettings.watchPaired ? EaseTokens.green : EaseTokens.inkSecondary)
                                        }

                                        Spacer()

                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(EaseTokens.inkTertiary)
                                    }
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 12)
                                }

                                Divider().padding(.leading, 62)

                                // 2. Shortcuts
                                rowButton {
                                    onOpenShortcuts?()
                                } destination: {
                                    ShortcutsView()
                                } label: {
                                    HStack(spacing: 12) {
                                        AppleShortcutsLogoBadge()

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Shortcuts")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(EaseTokens.ink)
                                            Text("Action Button & Control Center")
                                                .font(.caption)
                                                .foregroundStyle(EaseTokens.inkSecondary)
                                        }

                                        Spacer()

                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(EaseTokens.inkTertiary)
                                    }
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 12)
                                }

                                Divider().padding(.leading, 62)

                                // 3. Siri
                                HStack(spacing: 12) {
                                    SiriOrbLogoBadge()

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Siri")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EaseTokens.ink)
                                        Text("“Hey Siri, start Meetree recording”")
                                            .font(.caption)
                                            .foregroundStyle(EaseTokens.inkSecondary)
                                    }

                                    Spacer()

                                    Toggle("Siri", isOn: $siriEnabled)
                                        .labelsHidden()
                                        .tint(EaseTokens.green)
                                        .onChange(of: siriEnabled) { _, val in
                                            AppSettings.siriEnabled = val
                                        }
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 12)

                                Divider().padding(.leading, 62)

                                // 4. Calendar & Reminders
                                HStack(spacing: 12) {
                                    AppleCalendarLogoBadge(size: 34)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Calendar & Reminders")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EaseTokens.ink)
                                        Text(
                                            ek.hasCalendarAccess
                                                ? "\(ek.upcomingEvents.count) upcoming meeting(s) synced"
                                                : "Sync meetings & due action items"
                                        )
                                        .font(.caption)
                                        .foregroundStyle(EaseTokens.inkSecondary)
                                    }

                                    Spacer()

                                    Toggle("Calendar & Reminders", isOn: $calendarSyncEnabled)
                                        .labelsHidden()
                                        .tint(EaseTokens.green)
                                        .onChange(of: calendarSyncEnabled) { _, enabled in
                                            guard enabled else { return }
                                            if ek.needsCalendarSettingsRedirect {
                                                ek.openSystemSettings()
                                            } else {
                                                Task {
                                                    let calOk = await ek.requestCalendarAccess()
                                                    let remOk = await ek.requestRemindersAccess()
                                                    if calOk {
                                                        ek.loadEvents(daysAhead: 30)
                                                        syncBanner = "Synced \(ek.upcomingEvents.count) calendar meeting(s)\(remOk ? " & Reminders" : "")."
                                                    } else if ek.needsCalendarSettingsRedirect {
                                                        calendarSyncEnabled = false
                                                        ek.openSystemSettings()
                                                    }
                                                }
                                            }
                                        }
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 12)
                            }
                            .easeCard(cornerRadius: 20)
                            .padding(.bottom, 20)

                            // Settings Navigation Card
                            rowButton {
                                onOpenSettings?()
                            } destination: {
                                SettingsView()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "gearshape.fill")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 34, height: 34)
                                        .background(Color(hex: 0x636366))
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Settings")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EaseTokens.ink)
                                        Text("Privacy, transcription & account")
                                            .font(.caption)
                                            .foregroundStyle(EaseTokens.inkSecondary)
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EaseTokens.inkTertiary)
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 13)
                            }
                            .easeCard(cornerRadius: 20)
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 44)
                        .background(EaseTokens.bg)
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 28,
                                bottomLeadingRadius: 0,
                                bottomTrailingRadius: 0,
                                topTrailingRadius: 28,
                                style: .continuous
                            )
                        )
                        .shadow(color: Color.black.opacity(0.10), radius: 18, x: 0, y: -6)
                    }
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showEditProfile = true
                } label: {
                    Label("Edit", systemImage: "pencil")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel("Edit Profile")
            }
        }
        .sheet(isPresented: $showEditProfile) {
            EditProfileSheet(
                displayName: $displayName,
                userRole: $userRole,
                email: $email
            )
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
        .onAppear {
            ek.refreshStatuses()
            calendarSyncEnabled = ek.hasCalendarAccess || ek.remindersAuthStatus == .fullAccess
            if ek.hasCalendarAccess {
                ek.loadEvents(daysAhead: 30)
            }
        }
    }

    @ViewBuilder
    private func rowButton<Label: View, Dest: View>(
        action: @escaping () -> Void,
        @ViewBuilder destination: @escaping () -> Dest,
        @ViewBuilder label: () -> Label
    ) -> some View {
        if embeddedInStack {
            Button {
                EaseHaptics.tap()
                action()
            } label: {
                label().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(destination: destination) {
                label().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Edit Profile Sheet
private struct EditProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var displayName: String
    @Binding var userRole: String
    @Binding var email: String

    @State private var nameDraft = ""
    @State private var roleDraft = ""
    @State private var emailDraft = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientCanvas()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        Image("ProfileAvatar")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 84, height: 84)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: 3))
                            .shadow(color: Color.black.opacity(0.10), radius: 8, y: 4)

                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                Text("Name")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EaseTokens.inkSecondary)
                                    .frame(width: 56, alignment: .leading)
                                TextField("Full name", text: $nameDraft)
                                    .font(.subheadline)
                                    .foregroundStyle(EaseTokens.ink)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)

                            Divider().padding(.leading, 16)

                            HStack(spacing: 12) {
                                Text("Role")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EaseTokens.inkSecondary)
                                    .frame(width: 56, alignment: .leading)
                                TextField("Role", text: $roleDraft)
                                    .font(.subheadline)
                                    .foregroundStyle(EaseTokens.ink)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)

                            Divider().padding(.leading, 16)

                            HStack(spacing: 12) {
                                Text("Email")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EaseTokens.inkSecondary)
                                    .frame(width: 56, alignment: .leading)
                                TextField("Email", text: $emailDraft)
                                    .font(.subheadline)
                                    .keyboardType(.emailAddress)
                                    .textInputAutocapitalization(.never)
                                    .foregroundStyle(EaseTokens.ink)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                        .easeCard(cornerRadius: 20)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                }
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(EaseTokens.inkSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let cleanName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanRole = roleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanEmail = emailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleanName.isEmpty {
                            displayName = cleanName
                            AppSettings.userDisplayName = cleanName
                        }
                        if !cleanRole.isEmpty {
                            userRole = cleanRole
                            AppSettings.userRole = cleanRole
                        }
                        if !cleanEmail.isEmpty {
                            email = cleanEmail
                            AppSettings.userEmail = cleanEmail
                        }
                        EaseHaptics.done()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(EaseTokens.coralDeep)
                }
            }
            .onAppear {
                nameDraft = displayName
                roleDraft = userRole
                emailDraft = email
            }
        }
    }
}

// MARK: - Shortcuts Screen
struct ShortcutsView: View {
    @AppStorage("MEETREE_SHORTCUT_ACTION_BUTTON") private var actionButtonAdded = false
    @AppStorage("MEETREE_SHORTCUT_CONTROL_CENTER") private var controlCenterAdded = false

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        AppleShortcutsLogoBadge()
                            .scaleEffect(1.25)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Apple Shortcuts")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(EaseTokens.ink)
                            Text("Start recording in one tap from your iPhone hardware or Control Center.")
                                .font(.caption)
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .easeCard(cornerRadius: 20)

                    ShortcutDetailCard(
                        icon: "button.vertical.left.press.fill",
                        badgeColor: EaseTokens.coralSoft,
                        iconColor: EaseTokens.coralDeep,
                        title: "Action Button",
                        subtitle: "Side Button Hardware Trigger",
                        description: "Press and hold the iPhone Action Button to immediately launch Meetree and start capturing audio.",
                        isAdded: actionButtonAdded
                    ) {
                        EaseHaptics.done()
                        withAnimation(EaseTokens.springAnimation) {
                            actionButtonAdded.toggle()
                        }
                    }

                    ShortcutDetailCard(
                        icon: "switch.2",
                        badgeColor: EaseTokens.lilacSoft,
                        iconColor: EaseTokens.lilacDeep,
                        title: "iPhone Control Center",
                        subtitle: "Quick Control Toggle",
                        description: "Swipe down from the top-right corner of your iPhone to start or pause a meeting anytime.",
                        isAdded: controlCenterAdded
                    ) {
                        EaseHaptics.done()
                        withAnimation(EaseTokens.springAnimation) {
                            controlCenterAdded.toggle()
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SiriTipView(intent: StartRecordingIntent(), isVisible: .constant(true))
                        ShortcutsLink()
                    }
                    .padding(14)
                    .easeCard(cornerRadius: 20)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ShortcutDetailCard: View {
    let icon: String
    let badgeColor: Color
    let iconColor: Color
    let title: String
    let subtitle: String
    let description: String
    let isAdded: Bool
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 44, height: 44)
                    .background(badgeColor)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(EaseTokens.ink)
                    Text(subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(EaseTokens.inkSecondary)
                }

                Spacer()

                Button(action: onTap) {
                    Label(isAdded ? "Added" : "Add", systemImage: isAdded ? "checkmark" : "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isAdded ? EaseTokens.green : .white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(isAdded ? EaseTokens.greenSoft : EaseTokens.ink)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Text(description)
                .font(.subheadline)
                .lineSpacing(3.5)
                .foregroundStyle(EaseTokens.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .easeCard(cornerRadius: 22)
    }
}

// MARK: - Shared Ecosystem Badges
struct AppleWatchLogoBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: 0x1C1C1E))
                .frame(width: 34, height: 34)
            Image(systemName: "applewatch")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

struct SiriOrbLogoBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x1B1438), Color(hex: 0x0E0B1E)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 34, height: 34)

            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            Color(hex: 0xFF4F9A),
                            Color(hex: 0x8F4BE8),
                            Color(hex: 0x26C6FF),
                            Color(hex: 0x3EE5B1),
                            Color(hex: 0xFF4F9A)
                        ],
                        center: .center
                    )
                )
                .frame(width: 22, height: 22)
                .blur(radius: 1.2)

            Circle()
                .stroke(Color.white.opacity(0.65), lineWidth: 1.2)
                .frame(width: 15, height: 15)
        }
    }
}

struct AppleShortcutsLogoBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: 0x1E1D2B))
                .frame(width: 34, height: 34)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x3B9EFF), Color(hex: 0x2CD4B0)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(45))
                .offset(y: 4)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0xFF5A6E), Color(hex: 0xFF3B8D)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(45))
                .offset(y: -4)
        }
    }
}

struct AsanaLogoBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(hex: 0xFFF0F0))
                .frame(width: 28, height: 28)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color(hex: 0xF06A6A, alpha: 0.28), lineWidth: 0.7)
                )
            AsanaLogoMark(size: 16, color: Color(hex: 0xF06A6A))
        }
    }
}

struct AsanaLogoMark: View {
    var size: CGFloat = 16
    var color: Color = Color(hex: 0xF06A6A)

    var body: some View {
        let dot = size * 0.36
        ZStack {
            Circle()
                .fill(color)
                .frame(width: dot, height: dot)
                .offset(y: -size * 0.25)
            Circle()
                .fill(color)
                .frame(width: dot, height: dot)
                .offset(x: -size * 0.26, y: size * 0.20)
            Circle()
                .fill(color)
                .frame(width: dot, height: dot)
                .offset(x: size * 0.26, y: size * 0.20)
        }
        .frame(width: size, height: size)
    }
}

struct JiraLogoBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(hex: 0xEEF5FF))
                .frame(width: 28, height: 28)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color(hex: 0x2684FF, alpha: 0.28), lineWidth: 0.7)
                )
            JiraLogoMark(size: 16)
        }
    }
}

struct JiraLogoMark: View {
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                .fill(Color(hex: 0x0052CC))
                .frame(width: size * 0.44, height: size * 0.44)
                .rotationEffect(.degrees(45))
                .offset(x: -size * 0.16, y: size * 0.16)

            RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                .fill(Color(hex: 0x2684FF))
                .frame(width: size * 0.44, height: size * 0.44)
                .rotationEffect(.degrees(45))
                .offset(x: size * 0.16, y: -size * 0.16)
        }
        .frame(width: size, height: size)
    }
}

#if DEBUG
#Preview("Profile") {
    NavigationStack {
        ProfileView()
    }
    .modelContainer(EasePreviewData.container)
}
#endif
