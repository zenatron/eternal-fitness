import SwiftUI

@main
struct EternalFitnessApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(model.accent.color)
                .task { await model.bootstrap() }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active, model.session.isSignedIn else { return }
                    Task {
                        await model.workout.reconcile()
                        await model.loadRecovery()
                        // Picks up a Watch workout stopped after the phone's finish.
                        if await HealthLinker(api: model.api).reconcileRecent(allowImport: model.workout.active == nil) > 0 { model.historyRevision += 1 }
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    #if DEBUG
    @State private var preview = PreviewHarness.screen
    #endif

    var body: some View {
        Group {
            #if DEBUG
            if let screen = preview {
                PreviewRoot(initial: screen) { preview = nil }
            } else if model.session.isSignedIn && !model.needsSignIn {
                MainTabs()
            } else {
                SignInView()
            }
            #else
            if model.session.isSignedIn && !model.needsSignIn {
                MainTabs()
            } else {
                SignInView()
            }
            #endif
        }
        .animation(.default, value: model.session.isSignedIn)
        .onOpenURL { url in
            // An invite only fills in the address on the sign-in screen. A
            // signed-in app never switches servers because a link said so.
            guard let server = Session.server(fromInvite: url), !model.session.isSignedIn else { return }
            model.invitedServer = server
        }
    }
}

enum AppTab: Hashable { case today, workouts, history, progress, crew }

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @State private var tab: AppTab = .today
    @State private var showWorkout = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "flame", value: AppTab.today) {
                TodayView(openWorkout: { showWorkout = true }).showsNotices()
            }
            Tab("Workouts", systemImage: "dumbbell", value: AppTab.workouts) {
                WorkoutsView(openWorkout: { showWorkout = true }).showsNotices()
            }
            Tab("History", systemImage: "calendar", value: AppTab.history) {
                HistoryView().showsNotices()
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                ProgressScreen().showsNotices()
            }
            Tab("Crew", systemImage: "person.3", value: AppTab.crew) {
                CrewView().showsNotices()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: model.workout.active != nil) {
            WorkoutAccessory { showWorkout = true }
        }
        .fullScreenCover(isPresented: $showWorkout) {
            ActiveWorkoutView()
        }
        .fullScreenCover(item: Binding(get: { model.workout.lastResult.map(ResultBox.init) }, set: { if $0 == nil { model.workout.lastResult = nil } })) { box in
            FinishedSheet(result: box.result)
        }
        .onOpenURL { url in
            switch url.host() {
            case "workout": showWorkout = model.workout.active != nil
            case "today": tab = .today
            default: break
            }
        }
        .onAppear {
            WorkoutIntentBridge.openWorkout = { openWorkoutFromIntent() }
            if WorkoutIntentBridge.openRequested {
                WorkoutIntentBridge.openRequested = false
                openWorkoutFromIntent()
            }
        }
    }

    /// The control and Siri shortcut: the running workout, else the list to
    /// start one from.
    private func openWorkoutFromIntent() {
        if model.workout.active != nil { showWorkout = true } else { tab = .workouts }
    }
}

struct ResultBox: Identifiable {
    let id = UUID()
    let result: CompletionResult
}
