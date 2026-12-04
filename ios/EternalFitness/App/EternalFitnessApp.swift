import SwiftUI

@main
struct EternalFitnessApp: App {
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
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.session.isSignedIn && !model.needsSignIn {
                MainTabs()
            } else {
                SignInView()
            }
        }
        .animation(.default, value: model.session.isSignedIn)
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
                TodayView(openWorkout: { showWorkout = true })
            }
            Tab("Workouts", systemImage: "dumbbell", value: AppTab.workouts) {
                WorkoutsView(openWorkout: { showWorkout = true })
            }
            Tab("History", systemImage: "calendar", value: AppTab.history) {
                HistoryView()
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                ProgressScreen()
            }
            Tab("Crew", systemImage: "person.3", value: AppTab.crew) {
                CrewView()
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
            if url.host() == "workout" { showWorkout = model.workout.active != nil }
        }
    }
}

struct ResultBox: Identifiable {
    let id = UUID()
    let result: CompletionResult
}
