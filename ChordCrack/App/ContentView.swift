import SwiftUI
import FirebaseAnalytics

struct ContentView: View {
    @StateObject private var gameManager = GameManager()
    @StateObject private var audioManager = AudioManager()
    @StateObject private var userDataManager = UserDataManager()
    @ObservedObject private var accountManager = AccountManagementService.shared
    @State private var showTutorial = false
    @State private var showPracticePrototype = DesignDemo.isEnabled && ProcessInfo.processInfo.arguments.contains("--practice-prototype")

    @State private var showPrivacyPreview = DesignDemo.isEnabled && ProcessInfo.processInfo.arguments.contains("--privacy-preview")

    private let analytics = FirebaseAnalyticsManager.shared

    var body: some View {
        NavigationStack {
            if !userDataManager.isUsernameSet {
                UsernameSetupView()
                    .environmentObject(userDataManager)
            } else {
                HomeView()
                    .environmentObject(gameManager)
                    .environmentObject(audioManager)
                    .environmentObject(userDataManager)
            }
        }
        // Discard pushed Profile and Settings screens when the session ends.
        .id(userDataManager.isUsernameSet)
        .alert("Account Deleted", isPresented: $accountManager.showDeletionConfirmation) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your ChordCrack account and associated account data have been deleted.")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if DesignDemo.isEnabled {
                VStack(spacing: 0) {
                    Text("Design preview · Fictional progress · Synthesized audio")
                        .font(.caption2)
                        .foregroundStyle(ColorTheme.textSecondary)
                        .accessibilityIdentifier("design-preview-banner")
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(maxWidth: .infinity).padding(.bottom, 5)
                .background(ColorTheme.background)
            }
        }
        .preferredColorScheme(.dark)
        .tint(ColorTheme.primaryGreen)
        .onAppear {
            setupInitialState()
            analytics.trackScreenView("home")
        }
        .onChange(of: userDataManager.isUsernameSet) { oldValue, newValue in
            if !oldValue && newValue && userDataManager.isNewUser && !userDataManager.hasSeenTutorial {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    showTutorial = true
                }
            }
        }
        .onChange(of: userDataManager.hasSeenTutorial) { oldValue, newValue in
            if oldValue && !newValue && userDataManager.isUsernameSet {
                showTutorial = true
            }
        }
        .fullScreenCover(isPresented: $showPracticePrototype) {
            FiveRoundPracticeView()
        }
        .sheet(isPresented: $showPrivacyPreview) {
            PrivacySettingsView(privacySettings: .constant(.default), accountManager: .shared)
        }
        .fullScreenCover(isPresented: $showTutorial) {
            WelcomeTutorialView(showTutorial: $showTutorial)
                .onAppear {
                    analytics.trackTutorialStart()
                }
                .onDisappear {
                    if !userDataManager.hasSeenTutorial {
                        userDataManager.completeTutorial()
                    }
                }
        }
    }

    private func setupInitialState() {
        gameManager.setUserDataManager(userDataManager)
        gameManager.setAudioManager(audioManager)
        userDataManager.checkAuthenticationStatus()
    }
}

#Preview {
    ContentView()
}
