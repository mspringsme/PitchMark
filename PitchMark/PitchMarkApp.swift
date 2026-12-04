//
//  PitchMarkApp.swift
//  PitchMark
//
//  Created by Mark Springer on 9/16/25.
//

import SwiftUI
import FirebaseCore
import FirebaseAuth
import FirebaseAppCheck

private final class PitchMarkAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        return AppAttestProvider(app: app)
    }
}

struct RootView: View {
    private struct RootAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    @EnvironmentObject var authManager: AuthManager
    @EnvironmentObject var subscriptionManager: SubscriptionManager
    @State private var showDisplayCover = false
    @State private var showDisplayOnboarding = false
    @State private var showProPaywall = false
    @State private var rootAlert: RootAlert? = nil
    @State private var isDemoMode = false
    @AppStorage(PitchTrackerView.DefaultsKeys.didShowDisplayOnboarding) private var didShowDisplayOnboarding = false
    private let displayAppSearchURL = URL(string: "https://apps.apple.com/us/search?term=Pitchmark%20Display")!

    /// UI tests launch with `-UITestDemo` to open the local demo game
    /// directly - no sign-in, nothing written to Firestore.
    private static let isUITestDemo = ProcessInfo.processInfo.arguments.contains("-UITestDemo")
    /// `-UITestSignGrids`: Batter & Runner Grids on their own, in memory.
    private static let isUITestSignGrids = ProcessInfo.processInfo.arguments.contains("-UITestSignGrids")
    /// `-UITestRoster`: a team roster alone, in memory (RosterUITestHarness).
    private static let isUITestRoster = ProcessInfo.processInfo.arguments.contains("-UITestRoster")

    /// `-UITestMomentEditors`: a Moment's details screen on a test video.
    private static let isUITestMomentEditors = ProcessInfo.processInfo.arguments.contains("-UITestMomentEditors")

    /// `-UITestHomeActions`: Home's row of three and signed-in line alone.
    private static let isUITestHomeActions = ProcessInfo.processInfo.arguments.contains("-UITestHomeActions")

    /// `-UITestTourneys`: the Games row's Tourney Info button and screens,
    /// in memory (add `-UITestTourneysOpen` to start with the list open).
    private static let isUITestTourneys = ProcessInfo.processInfo.arguments.contains("-UITestTourneys")
    /// `-UITestPlayAnimations`: sample feed cards with their play animations.
    private static let isUITestPlayAnimations = ProcessInfo.processInfo.arguments.contains("-UITestPlayAnimations")
    /// `-UITestPitchReplay`: a follower's feed with sample Pitch Replays.
    private static let isUITestPitchReplay = ProcessInfo.processInfo.arguments.contains("-UITestPitchReplay")

    var body: some View {
        Group {
            if Self.isUITestSignGrids {
                SignGridUITestHarness()
            } else if Self.isUITestRoster {
                RosterUITestHarness()
            } else if JoinedTeamDemo.isOn && !ProcessInfo.processInfo.arguments.contains("-UITestHomeSchedule") {
                // A Family's view of a coach's team (JoinedTeam.swift).
                JoinedTeamUITestHarness()
            } else if Self.isUITestMomentEditors {
                MomentEditorsUITestHarness()
            } else if Self.isUITestHomeActions {
                HomeActionsUITestHarness()
            } else if Self.isUITestTourneys {
                TourneyUITestHarness()
            } else if Self.isUITestPlayAnimations {
                PlayAnimationsUITestHarness()
            } else if Self.isUITestPitchReplay {
                PitchReplayUITestHarness()
            } else if Self.isUITestDemo {
                PitchTrackerView(isDemoMode: true, onRequireSignIn: {})
                    .id("uitest-demo")
            } else if authManager.isCheckingAuth {
                SplashView()
            } else if authManager.isSignedIn {
                PitchTrackerView()
                    .id("signed-in-\(authManager.user?.uid ?? "unknown")")
            } else if isDemoMode {
                PitchTrackerView(
                    isDemoMode: true,
                    onRequireSignIn: {
                        isDemoMode = false
                    }
                )
                .id("demo")
            } else {
                SignInView {
                    isDemoMode = true
                }
            }
        }
        .overlay {
            if authManager.accountDeletionAcknowledgementID != nil {
                PitchMarkAccountDeletionAcknowledgementOverlay()
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(100)
            }
        }
        .animation(
            .easeInOut(duration: 0.2),
            value: authManager.accountDeletionAcknowledgementID
        )
        .fullScreenCover(isPresented: $showDisplayCover) {
            DisplayOnlyWindowView()
                .environmentObject(authManager)
                .fixedAppDynamicType()
        }
        .appSheet(isPresented: $showProPaywall, chrome: .handle) {
            ProPaywallView(
                title: "PitchMark Pro",
                message: "PitchMark Pro unlocks the main app features and gives you access to the separate Pitchmark Display companion app. You can install Display from the App Store after purchase.",
                allowsClose: true
            )
            .fixedAppDynamicType()
        }
        .appSheet(isPresented: $showDisplayOnboarding, chrome: .handle) {
            DisplayOnboardingView(
                displayAppSearchURL: displayAppSearchURL,
                openDisplayApp: {
                    guard let url = URL(string: "pitchmarkdisplay://"),
                          UIApplication.shared.canOpenURL(url) else {
                        return false
                    }
                    UIApplication.shared.open(url)
                    return true
                },
                dismissAction: {
                    didShowDisplayOnboarding = true
                    showDisplayOnboarding = false
                }
            )
            .fixedAppDynamicType()
        }
        .alert(item: $rootAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .onAppear {
            authManager.restoreSignIn() // ✅ safe here
        }
        // Feature flags (appConfig/flags): also when already signed in at
        // launch - the isSignedIn onChange below never fires for that.
        .task(id: authManager.isSignedIn) {
            if authManager.isSignedIn {
                AppFeatureFlagStore.shared.start()
                // Freeze and crash reports from iOS (HangReporter.swift).
                HangReporter.shared.start()
            }
        }
        .onOpenURL { url in
            if authManager.handleEmailSignInLink(url) {
                return
            }
            if handleRetailCheckoutReturn(url) {
                return
            }
            handleInviteLink(url)
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            guard let url = activity.webpageURL else { return }
            if authManager.handleEmailSignInLink(url) {
                return
            }
            if handleRetailCheckoutReturn(url) {
                return
            }
            handleInviteLink(url)
        }
        .onChange(of: authManager.isSignedIn) { _, isSignedIn in
            Task {
                await subscriptionManager.refreshForAuthStateChange(isSignedIn: isSignedIn)
            }
            if isSignedIn {
                isDemoMode = false
                AppFeatureFlagStore.shared.start()
                LiveGameService.shared.cleanupExpiredJoinArtifacts()
                if let token = UserDefaults.standard.string(forKey: "pendingInviteToken"), !token.isEmpty {
                    UserDefaults.standard.removeObject(forKey: "pendingInviteToken")
                    joinLiveGameByInviteToken(token)
                }
                // Pitcher sharing was removed (2026-11-30): drop any link
                // saved before sign-in by an older build.
                UserDefaults.standard.removeObject(forKey: "pendingPitcherInviteToken")
                if let shareId = UserDefaults.standard.string(forKey: "pendingTourneyShareId"), !shareId.isEmpty {
                    UserDefaults.standard.removeObject(forKey: "pendingTourneyShareId")
                    handleTourneyLink(shareId)
                }
                if let token = UserDefaults.standard.string(forKey: "pendingTeamInviteToken"), !token.isEmpty {
                    UserDefaults.standard.removeObject(forKey: "pendingTeamInviteToken")
                    handleTeamInviteLink(token)
                }
            } else {
                AppFeatureFlagStore.shared.stop()
                showDisplayCover = false
                showDisplayOnboarding = false
            }
        }
        .onChange(of: subscriptionManager.lastStatusMessage) { _, statusMessage in
            guard statusMessage == "Purchase successful. PitchMark Pro is now active.",
                  !didShowDisplayOnboarding else { return }
            DispatchQueue.main.async {
                showDisplayOnboarding = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .displayOnlyPresentRequested)) { _ in
            showDisplayCover = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .displayOnlyExitRequested)) { _ in
            showDisplayCover = false
        }
    }

    private func handleInviteLink(_ url: URL) {
        if let shareId = TourneyShareLink.shareId(from: url.absoluteString) {
            handleTourneyLink(shareId)
            return
        }
        // pitchmark-fb9f8.web.app/team/{token} (2026-11-22).
        if let token = TeamAccessRules.inviteToken(fromURL: url) {
            handleTeamInviteLink(token)
            return
        }
        // An old Share Pitcher link: sharing was removed (2026-11-30). Say
        // so rather than doing nothing on the tap.
        if let token = pitcherInviteToken(from: url), !token.isEmpty {
            rootAlert = RootAlert(
                title: "Link No Longer Works",
                message: "Sharing a pitcher between coaches has been retired. Ask the coach to add you to their team instead."
            )
            return
        }

        guard let token = inviteToken(from: url), !token.isEmpty else { return }
        if authManager.isSignedIn {
            joinLiveGameByInviteToken(token)
        } else {
            UserDefaults.standard.set(token, forKey: "pendingInviteToken")
        }
    }

    /// A shared Round Robin / Tourney Info link: save it to this user's
    /// Shared with Me list (after sign-in, if signed out) and say where it is.
    private func handleTourneyLink(_ shareId: String) {
        guard authManager.isSignedIn, let uid = authManager.user?.uid else {
            UserDefaults.standard.set(shareId, forKey: "pendingTourneyShareId")
            return
        }
        Task { @MainActor in
            do {
                let name = try await TourneyStore.followShared(shareId: shareId, uid: uid)
                rootAlert = RootAlert(
                    title: "Tourney Saved",
                    message: "\(name.isEmpty ? "The tourney" : name) is in Home → Games → Round Robin / Tourney Info, under Shared with Me."
                )
            } catch {
                rootAlert = RootAlert(title: "Couldn't Open Tourney", message: error.localizedDescription)
            }
        }
    }

    /// A team invite link: join the team (after sign-in, if signed out).
    private func handleTeamInviteLink(_ token: String) {
        guard authManager.isSignedIn else {
            UserDefaults.standard.set(token, forKey: "pendingTeamInviteToken")
            return
        }
        // A follower link makes a pending follower (GameFeedService).
        GameFeedService.shared.join(token: token, authManager: authManager) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(.followerPending(let teamName)):
                    rootAlert = RootAlert(
                        title: "Asked to Follow \(teamName)",
                        message: "The coach approves you. Then their games show under Home → Teams → Following."
                    )
                case .success(.familyPending(let teamName)):
                    rootAlert = RootAlert(
                        title: "Asked to Join \(teamName)",
                        message: "The coach approves you. Then the team is under Home → Teams → My Teams."
                    )
                case .success(.member(let team)):
                    rootAlert = RootAlert(
                        title: "You're on \(team.name)",
                        message: "The team's schedule is in Home → Games → Round Robin / Tourney Info."
                    )
                case .failure(let error):
                    rootAlert = RootAlert(title: "Couldn't Join Team", message: error.localizedDescription)
                }
            }
        }
    }

    private func handleRetailCheckoutReturn(_ url: URL) -> Bool {
        let normalizedPath = url.path.lowercased()
        switch normalizedPath {
        case "/stripe/success":
            UserDefaults.standard.set(true, forKey: "openOrderHistoryAfterCheckout")
            NotificationCenter.default.post(name: .retailCheckoutSucceeded, object: nil)
            return true
        case "/stripe/cancel":
            rootAlert = RootAlert(
                title: "Checkout Canceled",
                message: "No charge was made. You can return to the store and try again anytime."
            )
            return true
        default:
            return false
        }
    }

    private func joinLiveGameByInviteToken(_ token: String) {
        guard subscriptionManager.isPro else {
            showProPaywall = true
            return
        }

        LiveGameService.shared.joinLiveGameByInviteToken(token: token) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let liveId):
                    NotificationCenter.default.post(
                        name: .gameOrSessionChosen,
                        object: nil,
                        userInfo: [
                            "resolved": true,
                            "type": "liveGame",
                            "liveId": liveId
                        ]
                    )
                case .failure(let err):
                    debugLog("❌ Invite link join failed:", err.localizedDescription)
                }
            }
        }
    }

    private func inviteToken(from url: URL) -> String? {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let host = url.host?.lowercased()
        let path = url.path.lowercased()
        guard host == "join" || path == "/join" else { return nil }
        let token = components?.queryItems?.first(where: { $0.name == "token" })?.value
        return token
    }

    private func pitcherInviteToken(from url: URL) -> String? {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let host = url.host?.lowercased()
        let path = url.path.lowercased()
        guard host == "pitcher" || path == "/pitcher" else { return nil }
        let token = components?.queryItems?.first(where: { $0.name == "token" })?.value
        return token
    }
}

private struct PitchMarkAccountDeletionAcknowledgementOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.green)
                Text("Account Deleted")
                    .font(.headline)
                Text("Your account-associated app data was deleted or unlinked. Returning to sign in…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: 330)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(radius: 18)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Account deleted. Returning to sign in.")
        }
    }
}

private struct DisplayOnboardingView: View {
    let displayAppSearchURL: URL
    let openDisplayApp: () -> Bool
    let dismissAction: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showDisplayAppMissingAlert = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("PitchMark Display is a separate app")
                        .font(.title2.bold())

                    Text("PitchMark Pro unlocks access to the companion Display app, but it installs separately from the App Store.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 10) {
                        Label("Buy Pro in the main app", systemImage: "checkmark.circle.fill")
                        Label("Install Pitchmark Display from the App Store", systemImage: "arrow.down.circle.fill")
                        Label("Open Display when you are ready to run a live session", systemImage: "play.circle.fill")
                    }
                    .font(.subheadline)

                    VStack(spacing: 12) {
                        Link(destination: displayAppSearchURL) {
                            Label("Get Pitchmark Display", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            if !openDisplayApp() {
                                showDisplayAppMissingAlert = true
                            }
                        } label: {
                            Label("Open Display App", systemImage: "app.badge")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button("Maybe Later") {
                            dismissAction()
                            dismiss()
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 8)
                }
                .padding()
            }
            .navigationTitle("Display Setup")
            .navigationBarTitleDisplayMode(.inline)
            .appConfirmationDialog(
                isPresented: $showDisplayAppMissingAlert,
                title: "Display App Not Installed",
                message: "Install Pitchmark Display from the App Store, then open it when you are ready to run a live session.",
                primaryTitle: "Get Display",
                primaryAction: {
                    openURL(displayAppSearchURL)
                },
                secondaryTitle: "OK"
            )
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismissAction()
                        dismiss()
                    }
                }
            }
        }
    }
}

struct SplashView: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 16) {
//                Text("PitchMark")
//                    .font(.largeTitle).bold()
//                    .foregroundColor(.blue)

                Image("SoftballBaseballWtitle4")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 200, height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                
                ProgressView()
                    .progressViewStyle(.circular)
            }
        }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {

        // ✅ Set provider factory BEFORE configuring Firebase
        #if DEBUG
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        #else
        AppCheck.setAppCheckProviderFactory(PitchMarkAppCheckProviderFactory())
        #endif

        // ✅ Configure Firebase BEFORE touching AppCheck.appCheck()
        FirebaseApp.configure()

        FirebaseConfiguration.shared.setLoggerLevel(.warning)

        // ✅ Now it's safe to request an App Check token (prints debug token)
        #if DEBUG
        AppCheck.appCheck().token(forcingRefresh: true) { token, error in
            if let error = error {
                debugLog("❌ AppCheck token error:", error.localizedDescription)
            } else {
                debugLog("✅ AppCheck token fetched")
            }
        }
        #endif

        return true
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientationLock
    }

    static func setOrientationLock(_ lock: UIInterfaceOrientationMask) {
        orientationLock = lock
        DispatchQueue.main.async {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .forEach { scene in
                    scene.windows.first(where: { $0.isKeyWindow })?
                        .rootViewController?
                        .setNeedsUpdateOfSupportedInterfaceOrientations()
                }
        }
    }
}


@main
struct PitchMarkApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @StateObject private var authManager = AuthManager()
    @StateObject private var subscriptionManager = SubscriptionManager()
    /// Listening before the first games load can report (Home's Last / Live
    /// tile, LastLive.swift) - a late listener would miss it.
    @StateObject private var gamesLoadStatus = GamesLoadStatus.shared

    init() {
        // UI tests: an in-memory seed game ("ui-...") opened by one test is
        // saved as the open game and would leak into the next launch
        // ("A Game Is Open"). Real game ids and the demo game never match.
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-UITest") }),
           let open = UserDefaults.standard.string(forKey: PitchTrackerView.DefaultsKeys.activeGameId),
           open.hasPrefix("ui-") {
            UserDefaults.standard.removeObject(forKey: PitchTrackerView.DefaultsKeys.activeGameId)
            UserDefaults.standard.removeObject(forKey: PitchTrackerView.DefaultsKeys.activeGameOwnerUserId)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(authManager)
                .environmentObject(subscriptionManager)
                .fixedAppDynamicType()
        }
    }
}


extension UIApplication {
    func endEditing() {
        sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
