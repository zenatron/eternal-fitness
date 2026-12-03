import ActivityKit
import SwiftUI
import WidgetKit

@main
struct EternalWidgets: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
    }
}

/// Forge amber; the extension can't read the person's accent choice.
private let ember = Color(red: 0.93, green: 0.48, blue: 0.09)

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(name: context.attributes.workoutName, state: context.state)
                .activityBackgroundTint(nil)
                .widgetURL(URL(string: "eternalfitness://workout"))
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.restEndsAt != nil ? "Rest" : "Elapsed").font(.caption2).foregroundStyle(.secondary)
                        TimerText(state: state).font(.system(.title2, weight: .heavy).width(.compressed))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Sets").font(.caption2).foregroundStyle(.secondary)
                        Text("\(state.completedSets)/\(state.totalSets)")
                            .font(.system(.title2, weight: .heavy).width(.compressed))
                            .monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let exercise = state.currentExercise {
                            HStack {
                                Text(exercise).font(.headline).lineLimit(1)
                                Spacer()
                                if let next = state.nextSet { Text(next).font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
                            }
                        } else {
                            Text("All sets done. Finish when ready.").font(.headline)
                        }
                        ProgressView(value: Double(state.completedSets), total: Double(max(state.totalSets, 1)))
                            .tint(ember)
                        ActionRow(state: state)
                    }
                }
            } compactLeading: {
                Image(systemName: state.restEndsAt != nil ? "timer" : "flame.fill").foregroundStyle(ember)
            } compactTrailing: {
                TimerText(state: state)
                    .font(.system(.body, weight: .bold).width(.compressed))
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: state.restEndsAt != nil ? "timer" : "flame.fill").foregroundStyle(ember)
            }
            .widgetURL(URL(string: "eternalfitness://workout"))
            .keylineTint(ember)
        }
    }
}

/// Rest countdown when one runs, otherwise the workout's elapsed time.
private struct TimerText: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        Group {
            if let end = state.restEndsAt, end > .now {
                Text(timerInterval: Date.now...end, countsDown: true)
            } else if let origin = state.elapsedOrigin {
                Text(timerInterval: origin...Date.distantFuture, countsDown: false)
            } else {
                Text(Duration.seconds(state.pausedElapsed).formatted(.time(pattern: .minuteSecond)))
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
    }
}

private struct LockScreenView: View {
    let name: String
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(name, systemImage: "flame.fill")
                    .font(.headline)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    TimerText(state: state)
                        .font(.system(.title, weight: .heavy).width(.compressed))
                        .foregroundStyle(state.restEndsAt != nil ? ember : .primary)
                    Text(state.restEndsAt != nil ? "rest" : state.elapsedOrigin == nil ? "paused" : "elapsed")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let exercise = state.currentExercise {
                HStack {
                    Text("Next: \(exercise)").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if let next = state.nextSet { Text(next).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                }
            }
            ProgressView(value: Double(state.completedSets), total: Double(max(state.totalSets, 1))) {
                EmptyView()
            } currentValueLabel: {
                Text("\(state.completedSets) of \(state.totalSets) sets").font(.caption2)
            }
            .tint(ember)
            ActionRow(state: state)
        }
        .padding(16)
    }
}

/// The two moments you reach for the phone between sets, as buttons that work
/// without unlocking: tick off the set you just did, or deal with the rest timer.
private struct ActionRow: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            if let end = state.restEndsAt, end > .now {
                Button(intent: AddRestIntent()) {
                    Label("30s", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .tint(.secondary)
                Button(intent: SkipRestIntent()) {
                    Label("Skip rest", systemImage: "forward.end.fill").frame(maxWidth: .infinity)
                }
                .tint(ember)
            } else if state.currentExercise != nil {
                Button(intent: CompleteNextSetIntent()) {
                    Label(state.nextSet.map { "Done · \($0)" } ?? "Done set", systemImage: "checkmark")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .tint(ember)
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }
}
