import SwiftUI

struct OnboardingView: View {
    var onComplete: () -> Void

    @State private var page: Int = 0
    @State private var showLogin: Bool = false

    var body: some View {
        ZStack {
            AmbientCanvas()

            if showLogin {
                LoginScreenView(onComplete: finishOnboarding)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                VStack(spacing: 0) {
                    // Top Navigation Bar (Back on pages 1-3, Skip on all -> opens Sign In)
                    HStack {
                        if page > 0 {
                            Button {
                                EaseHaptics.tap()
                                withAnimation(EaseTokens.springAnimation) {
                                    page -= 1
                                }
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(EaseTokens.ink)
                                    .frame(width: 40, height: 40)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .overlay(Circle().stroke(EaseTokens.border, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                            .accessibilityLabel("Back")
                        } else {
                            Color.clear.frame(width: 40, height: 40)
                        }

                        Spacer()

                        Button {
                            EaseHaptics.tap()
                            withAnimation(EaseTokens.springAnimation) {
                                showLogin = true
                            }
                        } label: {
                            Text("Skip")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EaseTokens.inkSecondary)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(EaseTokens.border, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)

                    // Swipeable 4-Page Onboarding Flow
                    TabView(selection: $page) {
                        OpeningSlide()
                            .tag(0)

                        SyncSlide(isActive: page == 1)
                            .tag(1)

                        ThreadsSlide(isActive: page == 2)
                            .tag(2)

                        HandsFreeShowcaseSlide(isActive: page == 3)
                            .tag(3)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .animation(EaseTokens.springAnimation, value: page)

                    // Page Indicator Dots + Primary Action Pill
                    VStack(spacing: 18) {
                        HStack(spacing: 7) {
                            ForEach(0..<4, id: \.self) { idx in
                                Capsule()
                                    .fill(idx == page ? EaseTokens.coral : Color(hex: 0x111111, alpha: 0.16))
                                    .frame(width: idx == page ? 20 : 6, height: 6)
                                    .animation(EaseTokens.springAnimation, value: page)
                            }
                        }

                        Button {
                            EaseHaptics.tap()
                            withAnimation(EaseTokens.springAnimation) {
                                if page < 3 {
                                    page += 1
                                } else {
                                    showLogin = true
                                }
                            }
                        } label: {
                            Text(page == 3 ? "Get Started" : "Next")
                                .font(.body.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                                .background(EaseTokens.ink)
                                .clipShape(Capsule())
                                .shadow(color: Color(hex: 0x111111, alpha: 0.16), radius: 14, x: 0, y: 8)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
                .transition(.opacity)
            }
        }
    }

    private func finishOnboarding() {
        EaseHaptics.done()
        AppSettings.hasCompletedFirstLaunchConsent = true
        onComplete()
    }
}

// MARK: - Page 1: Minimal Animated Logo & Tagline

private struct OpeningSlide: View {
    @State private var logoAppeared = false
    @State private var titleAppeared = false
    @State private var taglineAppeared = false
    @State private var floating = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                EaseTokens.coral.opacity(0.18),
                                EaseTokens.lilac.opacity(0.24),
                                .clear
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: 155
                        )
                    )
                    .frame(width: 300, height: 300)
                    .scaleEffect(floating ? 1.06 : 0.96)
                    .opacity(logoAppeared ? 1 : 0)

                Image("MeetreeTreeIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 210, height: 230)
                    .scaleEffect(logoAppeared ? 1.0 : 0.62)
                    .opacity(logoAppeared ? 1.0 : 0.0)
                    .offset(y: logoAppeared ? (floating ? -6 : 4) : 18)
                    .shadow(color: EaseTokens.coral.opacity(0.16), radius: 22, x: 0, y: 14)
            }
            .padding(.bottom, 30)

            VStack(spacing: 10) {
                Text("Meetree")
                    .font(.system(size: 38, weight: .heavy))
                    .tracking(-1.2)
                    .foregroundStyle(EaseTokens.ink)
                    .scaleEffect(titleAppeared ? 1.0 : 0.94)
                    .opacity(titleAppeared ? 1 : 0)
                    .offset(y: titleAppeared ? 0 : 10)

                Text("Meetings That Remember")
                    .font(.title3.weight(.medium))
                    .tracking(-0.2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .opacity(taglineAppeared ? 1 : 0)
                    .offset(y: taglineAppeared ? 0 : 10)
            }
            .padding(.horizontal, 28)

            Spacer()
            Spacer()
        }
        .onAppear {
            withAnimation(.spring(response: 0.72, dampingFraction: 0.76)) {
                logoAppeared = true
            }
            withAnimation(.easeOut(duration: 0.55).delay(0.32)) {
                titleAppeared = true
            }
            withAnimation(.easeOut(duration: 0.55).delay(0.65)) {
                taglineAppeared = true
            }
            withAnimation(.easeInOut(duration: 3.0).repeatForever(autoreverses: true).delay(0.9)) {
                floating = true
            }
        }
    }
}

// MARK: - Page 2: Cross-Device Sync Guide

private struct SyncSlide: View {
    let isActive: Bool
    @State private var animateCards = false
    @State private var pulseSync = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tasks stay in sync\nacross every device.")
                    .font(.system(size: 32, weight: .heavy))
                    .tracking(-1.0)
                    .lineSpacing(1)
                    .foregroundStyle(EaseTokens.ink)

                Text("Update action items in Meetree or from any encrypted shared link.")
                    .font(.subheadline)
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .lineSpacing(2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 26)

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.35), lineWidth: 26)
                    .frame(width: 210, height: 210)
                    .offset(x: 130, y: -110)

                VStack(spacing: 16) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text("iPhone")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(EaseTokens.coralDeep)
                                Spacer()
                                Image(systemName: "iphone")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(EaseTokens.inkTertiary)
                            }

                            SyncTaskItemRow(title: "Send Q4 deck", checked: true)
                            SyncTaskItemRow(title: "Book QA slot", checked: pulseSync)
                            SyncTaskItemRow(title: "Share notes", checked: false)

                            Spacer(minLength: 2)
                        }
                        .padding(11)
                        .frame(width: 132, height: 146)
                        .background(EaseTokens.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(EaseTokens.ink, lineWidth: 2.5)
                        )
                        .shadow(color: Color(hex: 0x111111, alpha: 0.10), radius: 12, x: 0, y: 6)
                        .offset(y: animateCards ? 0 : 12)
                        .opacity(animateCards ? 1 : 0.4)

                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.9))
                                .frame(width: 32, height: 32)
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(EaseTokens.coralDeep)
                                .rotationEffect(.degrees(pulseSync ? 180 : 0))
                        }
                        .shadow(color: Color.black.opacity(0.08), radius: 6, y: 3)

                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 4) {
                                Image(systemName: "link")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(EaseTokens.lilacDeep)
                                Text("Web Link")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(EaseTokens.inkSecondary)
                            }

                            SyncTaskItemRow(title: "Send Q4 deck", checked: true)
                            SyncTaskItemRow(title: "Book QA slot", checked: pulseSync)
                            SyncTaskItemRow(title: "Share notes", checked: false)

                            Spacer(minLength: 2)
                        }
                        .padding(11)
                        .frame(width: 132, height: 146)
                        .background(EaseTokens.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(EaseTokens.border, lineWidth: 1)
                        )
                        .shadow(color: Color(hex: 0x111111, alpha: 0.08), radius: 12, x: 0, y: 6)
                        .offset(y: animateCards ? 0 : 18)
                        .opacity(animateCards ? 1 : 0.4)
                    }

                    HStack(spacing: 10) {
                        MeetreeMascotView(pose: .checklistNew, size: 42, style: .float)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pulseSync ? "Synced everywhere" : "Updating live…")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                            Text("Check off once, updated on all devices")
                                .font(.caption2)
                                .foregroundStyle(Color.white.opacity(0.78))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(EaseTokens.ink)
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.14), radius: 8, y: 4)
                }
                .padding(.vertical, 24)
                .padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: 336)
            .background(EaseTokens.lilacGradient)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.7), lineWidth: 1)
            )
            .padding(.horizontal, 20)

            Spacer()
        }
        .onChange(of: isActive, initial: true) { _, active in
            if active {
                withAnimation(EaseTokens.springAnimation) {
                    animateCards = true
                }
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    pulseSync = true
                }
            }
        }
    }
}

private struct SyncTaskItemRow: View {
    let title: String
    let checked: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(checked ? EaseTokens.coralDeep : EaseTokens.inkTertiary)
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(checked ? EaseTokens.inkSecondary : EaseTokens.ink)
                .strikethrough(checked)
                .lineLimit(1)
        }
    }
}

// MARK: - Page 3: Threads / Meetings Guide

private struct ThreadsSlide: View {
    let isActive: Bool
    @State private var animateDeck = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Everything, grouped\nby thread.")
                    .font(.system(size: 32, weight: .heavy))
                    .tracking(-1.0)
                    .lineSpacing(1)
                    .foregroundStyle(EaseTokens.ink)

                Text("Related meetings, decisions, and people stay on your iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .lineSpacing(2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 26)

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.35), lineWidth: 26)
                    .frame(width: 210, height: 210)
                    .offset(x: 130, y: -110)

                VStack(spacing: 18) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(EaseTokens.coralBentoGradient)
                            .frame(width: 236, height: 124)
                            .offset(y: -14)

                        HStack(spacing: -28) {
                            MiniMeetingPaper(rotation: -7, icon: "mic.fill")
                            MiniMeetingPaper(rotation: 6, icon: "doc.text.fill")
                        }
                        .offset(y: animateDeck ? -50 : -32)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Q3 Product Launch")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                Spacer()
                                Image(systemName: "rectangle.stack.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            Text("3 meetings · 2 decisions")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        .padding(16)
                        .frame(width: 252, height: 84, alignment: .bottomLeading)
                        .background(EaseTokens.smokedInkDeckGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(Color.white.opacity(0.20), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.18), radius: 14, y: 8)
                    }
                    .padding(.top, 28)

                    HStack(spacing: 10) {
                        MeetreeMascotView(pose: .pointing, size: 36, style: .float)
                        AvatarStack(
                            participants: ["Aarav Sharma", "Rohan Verma", "Maya Patel"],
                            borderColor: .white
                        )
                        Text("Stored locally on iPhone")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(EaseTokens.ink)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color.white.opacity(0.92))
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.06), radius: 8, y: 4)
                    .offset(y: animateDeck ? 0 : 10)
                    .opacity(animateDeck ? 1 : 0.4)
                }
                .padding(.vertical, 24)
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: 336)
            .background(EaseTokens.lilacGradient)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.7), lineWidth: 1)
            )
            .padding(.horizontal, 20)

            Spacer()
        }
        .onChange(of: isActive, initial: true) { _, active in
            if active {
                withAnimation(EaseTokens.springAnimation.delay(0.08)) {
                    animateDeck = true
                }
            }
        }
    }
}

// MARK: - Page 4: Hands-Free Hardware Showcase

private struct HandsFreeShowcaseSlide: View {
    let isActive: Bool
    @State private var pulseWave = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your Action Button.\nYour Meeting Recorder.")
                            .font(.system(size: 30, weight: .heavy))
                            .tracking(-0.9)
                            .lineSpacing(1)
                            .foregroundStyle(EaseTokens.ink)

                        Text("Start recording instantly, without opening Meetree.")
                            .font(.subheadline)
                            .foregroundStyle(EaseTokens.inkSecondary)
                    }

                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.35), lineWidth: 26)
                            .frame(width: 210, height: 210)
                            .offset(x: 120, y: -110)

                        VStack(spacing: 12) {
                            Image("OnboardingActionButton")
                                .resizable()
                                .scaledToFit()
                                .frame(height: 210)
                                .shadow(color: Color.black.opacity(0.14), radius: 14, y: 8)

                            HStack(spacing: 10) {
                                Text("Press & hold")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(EaseTokens.ink)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(.white)
                                    .clipShape(Capsule())

                                Text("Ready to record")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(EaseTokens.ink)
                                    .clipShape(Capsule())
                            }

                            Text("Settings > Action Button > Shortcut")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                        .padding(.vertical, 18)
                        .padding(.horizontal, 14)
                    }
                    .frame(maxWidth: .infinity)
                    .background(EaseTokens.lilacGradient)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.white.opacity(0.7), lineWidth: 1)
                    )
                }

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Just Say It.\nSiri Starts It.")
                            .font(.system(size: 30, weight: .heavy))
                            .tracking(-0.9)
                            .lineSpacing(1)
                            .foregroundStyle(EaseTokens.ink)

                        Text("Tell Siri to start a new meeting in Meetree.")
                            .font(.subheadline)
                            .foregroundStyle(EaseTokens.inkSecondary)
                    }

                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.35), lineWidth: 26)
                            .frame(width: 210, height: 210)
                            .offset(x: 120, y: -110)

                        VStack(spacing: 12) {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 3) {
                                        ForEach(0..<12, id: \.self) { idx in
                                            Capsule()
                                                .fill(EaseTokens.coral)
                                                .frame(
                                                    width: 3,
                                                    height: pulseWave
                                                        ? CGFloat(10 + (idx % 4) * 6)
                                                        : CGFloat(7 + ((idx + 2) % 3) * 5)
                                                )
                                        }
                                    }
                                    .frame(height: 28)

                                    Text("“Hey Siri, start a new meeting in Meetree.”")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(EaseTokens.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Image("OnboardingSiriPhone")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 215)
                                    .shadow(color: Color.black.opacity(0.16), radius: 14, y: 8)
                            }

                            Text("A familiar voice. A meeting already recording.")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                        .padding(.vertical, 18)
                        .padding(.horizontal, 16)
                    }
                    .frame(maxWidth: .infinity)
                    .background(EaseTokens.lilacGradient)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.white.opacity(0.7), lineWidth: 1)
                    )
                }

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Hands-Free. Even\nWithout Your iPhone.")
                            .font(.system(size: 30, weight: .heavy))
                            .tracking(-0.9)
                            .lineSpacing(1)
                            .foregroundStyle(EaseTokens.ink)

                        Text("Use your Apple Watch gesture to control Meetree.")
                            .font(.subheadline)
                            .foregroundStyle(EaseTokens.inkSecondary)
                    }

                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.35), lineWidth: 26)
                            .frame(width: 210, height: 210)
                            .offset(x: 120, y: -110)

                        VStack(spacing: 12) {
                            Image("OnboardingWatchUltra")
                                .resizable()
                                .scaledToFit()
                                .frame(height: 205)
                                .shadow(color: Color.black.opacity(0.14), radius: 14, y: 8)

                            VStack(spacing: 3) {
                                Text("Double Tap")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(EaseTokens.ink)
                                Text("Touch thumb and index finger twice.")
                                    .font(.caption)
                                    .foregroundStyle(EaseTokens.inkSecondary)
                            }

                            Text("No hand gesture? Tap Record in the app.")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(EaseTokens.inkSecondary)
                        }
                        .padding(.vertical, 18)
                        .padding(.horizontal, 14)
                    }
                    .frame(maxWidth: .infinity)
                    .background(EaseTokens.lilacGradient)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.white.opacity(0.7), lineWidth: 1)
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .onChange(of: isActive, initial: true) { _, active in
            if active {
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                    pulseWave = true
                }
            }
        }
    }
}

// MARK: - Sign In Screen (Apple · Google · Email + Privacy Note)

private struct LoginScreenView: View {
    var onComplete: () -> Void
    @State private var showEmailForm = false
    @State private var email = ""
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 14) {
                Image("MeetreeTreeIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 104, height: 114)
                    .shadow(color: EaseTokens.coral.opacity(0.16), radius: 14, y: 8)

                Text("Sign in to Meetree")
                    .font(.system(size: 30, weight: .heavy))
                    .tracking(-0.8)
                    .foregroundStyle(EaseTokens.ink)

                Text("Meetings stay stored on your iPhone.\nAlways confirm consent before recording.")
                    .font(.caption)
                    .foregroundStyle(EaseTokens.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, 32)

            VStack(spacing: 12) {
                Button {
                    if AppSettings.userDisplayName.isEmpty {
                        AppSettings.userDisplayName = "Aarav Sharma"
                    }
                    onComplete()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "apple.logo")
                            .font(.body.weight(.semibold))
                        Text("Continue with Apple")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(EaseTokens.ink)
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.14), radius: 10, y: 5)
                }
                .buttonStyle(.plain)

                Button {
                    if AppSettings.userDisplayName.isEmpty {
                        AppSettings.userDisplayName = "Aarav Sharma"
                    }
                    onComplete()
                } label: {
                    HStack(spacing: 10) {
                        GoogleGLogoMark()
                        Text("Continue with Google")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(EaseTokens.ink)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(EaseTokens.surface)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(EaseTokens.border, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.05), radius: 8, y: 3)
                }
                .buttonStyle(.plain)

                if showEmailForm {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "person.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EaseTokens.coralDeep)
                            TextField("Your name", text: $name)
                                .font(.subheadline)
                                .textInputAutocapitalization(.words)
                                .foregroundStyle(EaseTokens.ink)
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                        .background(EaseTokens.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EaseTokens.border, lineWidth: 1))

                        HStack(spacing: 10) {
                            Image(systemName: "envelope.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EaseTokens.coralDeep)
                            TextField("Work email", text: $email)
                                .font(.subheadline)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .foregroundStyle(EaseTokens.ink)
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                        .background(EaseTokens.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(EaseTokens.border, lineWidth: 1))

                        Button {
                            let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleanName.isEmpty {
                                AppSettings.userDisplayName = cleanName
                            } else if AppSettings.userDisplayName.isEmpty {
                                AppSettings.userDisplayName = "Aarav Sharma"
                            }
                            if !cleanEmail.isEmpty {
                                AppSettings.userEmail = cleanEmail
                            }
                            onComplete()
                        } label: {
                            Text("Continue")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(EaseTokens.coralBentoGradient)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .easeCard(cornerRadius: 20)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    Button {
                        withAnimation(EaseTokens.springAnimation) {
                            showEmailForm = true
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "envelope.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Continue with Email")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(EaseTokens.coralBentoGradient)
                        .clipShape(Capsule())
                        .shadow(color: EaseTokens.coral.opacity(0.24), radius: 10, y: 5)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 22)

            Spacer()
            Spacer()
        }
    }
}

private struct GoogleGLogoMark: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let sx = w / 24.0
            let sy = h / 24.0

            var blue = Path()
            blue.move(to: CGPoint(x: 23.745 * sx, y: 12.27 * sy))
            blue.addCurve(to: CGPoint(x: 23.545 * sx, y: 9.82 * sy), control1: CGPoint(x: 23.745 * sx, y: 11.42 * sy), control2: CGPoint(x: 23.675 * sx, y: 10.60 * sy))
            blue.addLine(to: CGPoint(x: 12.245 * sx, y: 9.82 * sy))
            blue.addLine(to: CGPoint(x: 12.245 * sx, y: 14.46 * sy))
            blue.addLine(to: CGPoint(x: 18.705 * sx, y: 14.46 * sy))
            blue.addCurve(to: CGPoint(x: 15.925 * sx, y: 17.50 * sy), control1: CGPoint(x: 18.425 * sx, y: 15.95 * sy), control2: CGPoint(x: 17.585 * sx, y: 17.22 * sy))
            blue.addLine(to: CGPoint(x: 15.925 * sx, y: 20.51 * sy))
            blue.addLine(to: CGPoint(x: 20.385 * sx, y: 20.51 * sy))
            blue.addCurve(to: CGPoint(x: 23.745 * sx, y: 12.27 * sy), control1: CGPoint(x: 22.995 * sx, y: 18.10 * sy), control2: CGPoint(x: 23.745 * sx, y: 15.44 * sy))
            blue.closeSubpath()
            context.fill(blue, with: .color(Color(hex: 0x4285F4)))

            var green = Path()
            green.move(to: CGPoint(x: 12.245 * sx, y: 24.0 * sy))
            green.addCurve(to: CGPoint(x: 20.385 * sx, y: 20.51 * sy), control1: CGPoint(x: 15.485 * sx, y: 24.0 * sy), control2: CGPoint(x: 18.205 * sx, y: 22.92 * sy))
            green.addLine(to: CGPoint(x: 15.925 * sx, y: 17.50 * sy))
            green.addCurve(to: CGPoint(x: 12.245 * sx, y: 18.92 * sy), control1: CGPoint(x: 14.815 * sx, y: 18.25 * sy), control2: CGPoint(x: 13.635 * sx, y: 18.92 * sy))
            green.addCurve(to: CGPoint(x: 5.565 * sx, y: 14.23 * sy), control1: CGPoint(x: 9.415 * sx, y: 18.92 * sy), control2: CGPoint(x: 7.005 * sx, y: 17.01 * sy))
            green.addLine(to: CGPoint(x: 0.965 * sx, y: 14.23 * sy))
            green.addLine(to: CGPoint(x: 0.965 * sx, y: 17.34 * sy))
            green.addCurve(to: CGPoint(x: 12.245 * sx, y: 24.0 * sy), control1: CGPoint(x: 3.145 * sx, y: 21.66 * sy), control2: CGPoint(x: 7.365 * sx, y: 24.0 * sy))
            green.closeSubpath()
            context.fill(green, with: .color(Color(hex: 0x34A853)))

            var yellow = Path()
            yellow.move(to: CGPoint(x: 5.565 * sx, y: 14.23 * sy))
            yellow.addCurve(to: CGPoint(x: 5.215 * sx, y: 12.0 * sy), control1: CGPoint(x: 5.345 * sx, y: 13.57 * sy), control2: CGPoint(x: 5.215 * sx, y: 12.80 * sy))
            yellow.addCurve(to: CGPoint(x: 5.565 * sx, y: 9.77 * sy), control1: CGPoint(x: 5.215 * sx, y: 11.20 * sy), control2: CGPoint(x: 5.345 * sx, y: 10.43 * sy))
            yellow.addLine(to: CGPoint(x: 5.565 * sx, y: 6.66 * sy))
            yellow.addLine(to: CGPoint(x: 0.965 * sx, y: 6.66 * sy))
            yellow.addCurve(to: CGPoint(x: 0.245 * sx, y: 12.0 * sy), control1: CGPoint(x: 0.345 * sx, y: 8.27 * sy), control2: CGPoint(x: 0.245 * sx, y: 10.09 * sy))
            yellow.addCurve(to: CGPoint(x: 0.965 * sx, y: 17.34 * sy), control1: CGPoint(x: 0.245 * sx, y: 13.91 * sy), control2: CGPoint(x: 0.345 * sx, y: 15.73 * sy))
            yellow.addLine(to: CGPoint(x: 5.565 * sx, y: 14.23 * sy))
            yellow.closeSubpath()
            context.fill(yellow, with: .color(Color(hex: 0xFBBC05)))

            var red = Path()
            red.move(to: CGPoint(x: 12.245 * sx, y: 5.08 * sy))
            red.addCurve(to: CGPoint(x: 16.845 * sx, y: 6.88 * sy), control1: CGPoint(x: 14.005 * sx, y: 5.08 * sy), control2: CGPoint(x: 15.585 * sx, y: 5.68 * sy))
            red.addLine(to: CGPoint(x: 20.475 * sx, y: 3.25 * sy))
            red.addCurve(to: CGPoint(x: 12.245 * sx, y: 0.0 * sy), control1: CGPoint(x: 18.285 * sx, y: 1.21 * sy), control2: CGPoint(x: 15.485 * sx, y: 0.0 * sy))
            red.addCurve(to: CGPoint(x: 0.965 * sx, y: 6.66 * sy), control1: CGPoint(x: 7.365 * sx, y: 0.0 * sy), control2: CGPoint(x: 3.145 * sx, y: 2.34 * sy))
            red.addLine(to: CGPoint(x: 5.565 * sx, y: 9.77 * sy))
            red.addCurve(to: CGPoint(x: 12.245 * sx, y: 5.08 * sy), control1: CGPoint(x: 7.005 * sx, y: 6.99 * sy), control2: CGPoint(x: 9.415 * sx, y: 5.08 * sy))
            red.closeSubpath()
            context.fill(red, with: .color(Color(hex: 0xEA4335)))
        }
        .frame(width: 20, height: 20)
    }
}

private struct MiniMeetingPaper: View {
    let rotation: Double
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(EaseTokens.coralDeep)
                .frame(width: 22, height: 22)
                .background(EaseTokens.coralSoft)
                .clipShape(Circle())

            Capsule()
                .fill(EaseTokens.surfaceMuted)
                .frame(width: 68, height: 5)
            Capsule()
                .fill(EaseTokens.surfaceMuted)
                .frame(width: 48, height: 5)
        }
        .padding(11)
        .frame(width: 102, height: 76, alignment: .topLeading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 4)
        .rotationEffect(.degrees(rotation))
    }
}

#Preview("Onboarding") {
    OnboardingView {}
}
