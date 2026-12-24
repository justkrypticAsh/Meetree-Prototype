import SwiftUI

#if os(iOS) || os(watchOS)
import WatchConnectivity
#endif

struct WatchRemoteCompanionView: View {
    @StateObject private var watchManager = WatchConnectivityManager.shared
    @State private var isRecording = false
    @State private var timerText = "00:00"
    @State private var pulse = false
    @State private var alertMessage: String?
    @State private var showAlert = false
    @State private var watchPaired = AppSettings.watchPaired

    var body: some View {
        ZStack {
            AmbientCanvas()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    // Apple Watch Hardware Mockup
                    ZStack(alignment: .trailing) {
                        VStack(spacing: 14) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(hex: 0x2B2B30))
                                .frame(width: 8, height: 28)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(hex: 0x2B2B30))
                                .frame(width: 5, height: 34)
                        }
                        .offset(x: 6, y: -6)

                        VStack(spacing: 8) {
                            ZStack {
                                if watchPaired {
                                    Circle()
                                        .stroke(EaseTokens.coral.opacity(0.35), lineWidth: 2)
                                        .frame(width: 24, height: 24)
                                        .scaleEffect(pulse ? 1.4 : 0.9)
                                        .opacity(pulse ? 0.0 : 1.0)
                                }
                                Circle()
                                    .fill(isRecording ? Color(hex: 0xEF4444) : (watchPaired ? Color(hex: 0xFF5733) : EaseTokens.inkSecondary))
                                    .frame(width: 10, height: 10)
                            }
                            .padding(.bottom, 2)

                            Text(isRecording ? timerText : "Meetree")
                                .font(.title3.weight(.heavy).monospacedDigit())
                                .foregroundStyle(.white)

                            Text(isRecording ? "Recording" : (watchManager.isWatchReachable ? "Watch Connected" : (watchPaired ? "Paired & Ready" : "Disconnected")))
                                .font(.caption2)
                                .foregroundStyle(Color.white.opacity(0.72))
                        }
                        .frame(width: 158, height: 192)
                        .background(Color(hex: 0x141416))
                        .clipShape(RoundedRectangle(cornerRadius: 42, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 42, style: .continuous)
                                .stroke(Color(hex: 0x2B2B30), lineWidth: 4.5)
                        )
                        .shadow(color: Color.black.opacity(0.22), radius: 22, x: 0, y: 14)
                    }
                    .padding(.top, 28)
                    .padding(.bottom, 24)

                    Text("One-Tap Capture")
                        .font(.title.weight(.heavy))
                        .tracking(-0.7)
                        .foregroundStyle(EaseTokens.ink)
                        .padding(.bottom, 6)

                    Text("Start, pause, and stop recordings directly from your wrist.")
                        .font(.subheadline)
                        .foregroundStyle(EaseTokens.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 22)

                    VStack(spacing: 12) {
                        Button {
                            if isRecording {
                                requestStopFromWatch()
                            } else {
                                requestStartFromWatch()
                            }
                        } label: {
                            Label(
                                isRecording ? "Stop Wrist Recording" : "Start Wrist Recording",
                                systemImage: isRecording ? "stop.fill" : "record.circle.fill"
                            )
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background {
                                if isRecording {
                                    Color(hex: 0xEF4444)
                                } else {
                                    EaseTokens.coralBentoGradient
                                }
                            }
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(EaseTokens.springAnimation) {
                                watchPaired.toggle()
                                AppSettings.watchPaired = watchPaired
                            }
                            EaseHaptics.tap()
                        } label: {
                            Text(watchPaired ? "Disconnect Apple Watch" : "Pair Apple Watch")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EaseTokens.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(EaseTokens.surfaceMuted)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
        .alert("Meetree Notice", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func requestStartFromWatch() {
        #if os(iOS) || os(watchOS)
        guard WCSession.isSupported() && WCSession.default.isReachable else {
            alertMessage = "Apple Watch is not reachable right now. Ensure Meetree is open on your paired watch."
            showAlert = true
            return
        }

        WCSession.default.sendMessage(["command": "START"]) { reply in
            DispatchQueue.main.async {
                if let success = reply["success"] as? Bool, success {
                    self.isRecording = true
                } else {
                    self.alertMessage = reply["message"] as? String ?? "Consent required on iPhone first."
                    self.showAlert = true
                }
            }
        } errorHandler: { error in
            DispatchQueue.main.async {
                self.alertMessage = "Failed to communicate with Watch: \(error.localizedDescription)"
                self.showAlert = true
            }
        }
        #else
        alertMessage = "WatchConnectivity is not available on this platform."
        showAlert = true
        #endif
    }

    private func requestStopFromWatch() {
        #if os(iOS) || os(watchOS)
        guard WCSession.isSupported() && WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["command": "STOP"]) { _ in
            DispatchQueue.main.async {
                self.isRecording = false
                self.timerText = "00:00"
            }
        } errorHandler: { _ in }
        #endif
    }
}

#if DEBUG
#Preview("Watch Remote") {
    NavigationStack {
        WatchRemoteCompanionView()
    }
}
#endif
