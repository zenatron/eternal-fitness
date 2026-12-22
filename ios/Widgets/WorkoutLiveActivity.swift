import ActivityKit
import SwiftUI
import WidgetKit

@main
struct EternalWidgets: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        ForgeWidget()
        OpenWorkoutControl()
        DoneSetControl()
    }
}

/// The person's accent, carried in the activity's attributes because the
/// extension can't read the app's settings. Set once at the top of each
/// presentation; every piece below reads it from the environment.
private extension EnvironmentValues {
    @Entry var ember = Color(red: 0.93, green: 0.48, blue: 0.09)
}

private extension WorkoutActivityAttributes {
    var ember: Color { let c = accentRGB; return Color(red: c.red, green: c.green, blue: c.blue) }
}

private extension ActivityViewContext<WorkoutActivityAttributes> {
    /// The state to draw. The activity only goes stale when its rest runs out
    /// (see LiveActivityController), so a stale one has no rest left to show.
    /// The system gets to it within half a minute or so, not on the second.
    var shown: WorkoutActivityAttributes.ContentState {
        var state = state
        if isStale { state.restEndsAt = nil }
        return state
    }
}

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(name: context.attributes.workoutName, state: context.shown)
                .environment(\.ember, context.attributes.ember)
                .activityBackgroundTint(nil)
                .widgetURL(URL(string: "eternalfitness://workout"))
        } dynamicIsland: { context in
            let state = context.shown
            let ember = context.attributes.ember
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.workoutName, systemImage: "flame.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(["\(state.completedSets) of \(state.totalSets)", state.heartRate.map { "♥︎ \($0)" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    // The island has the Lock Screen's height cap plus a header
                    // row, so the button shares the ticks' row here as well: on
                    // a row of its own its bottom edge was cut off.
                    VStack(alignment: .leading, spacing: 10) {
                        NowBlock(state: state, timerSize: .title)
                        HStack(spacing: 12) {
                            SetTicks(done: state.completedSets, total: state.totalSets)
                            ActionRow(state: state).fixedSize()
                        }
                    }
                    .padding(.horizontal, 4)
                    .environment(\.ember, ember)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                }
            } compactLeading: {
                Image(systemName: state.symbol).foregroundStyle(ember)
            } compactTrailing: {
                TimerText(state: state)
                    .font(.system(.body, weight: .bold).width(.compressed))
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: state.symbol).foregroundStyle(ember)
            }
            .widgetURL(URL(string: "eternalfitness://workout"))
            .keylineTint(ember)
        }
    }
}

private extension WorkoutActivityAttributes.ContentState {
    /// What the workout is doing, for the Dynamic Island's one-glyph spots.
    var symbol: String { isResting ? "timer" : elapsedOrigin == nil ? "pause.fill" : "flame.fill" }

    /// "♥︎ 128 · 212 kcal" while the Watch records alongside.
    var watchFigures: String? {
        let parts = [heartRate.map { "♥︎ \($0)" }, activeCalories.map { "\($0) kcal" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
                Text(origin, style: .timer)
            } else {
                Text(Duration.seconds(state.pausedElapsed).formatted(.time(pattern: .minuteSecond)))
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
    }
}

/// The Lock Screen banner. The system caps it at 160 pt tall, so it is two
/// rows with room to spare (about 115 pt at the default text size), and text
/// size is capped where the rows would still fit: what's next beside the
/// clock, then the set ticks beside the one button.
private struct LockScreenView: View {
    let name: String
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NowBlock(state: state, timerSize: .title2,
                     header: ["\(state.completedSets) of \(state.totalSets)", state.watchFigures].compactMap { $0 }.joined(separator: " · "),
                     compact: true)
            HStack(spacing: 12) {
                SetTicks(done: state.completedSets, total: state.totalSets)
                ActionRow(state: state).fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// What to do now on the left, the clock on the right. The exercise is the
/// headline; its numbers sit under it in the figure face, as on the set row.
private struct NowBlock: View {
    @Environment(\.ember) private var ember
    let state: WorkoutActivityAttributes.ContentState
    let timerSize: Font.TextStyle
    /// Set count beside the "Up next" line, where the Lock Screen has no header row.
    var header: String? = nil
    /// Lock Screen: a smaller name line, to stay well inside the height cap.
    var compact = false

    private var resting: Bool { state.isResting }

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text([resting ? "Resting · up next" : state.currentExercise == nil ? "All sets done" : "Up next", header]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ember)
                    .monospacedDigit()
                    .lineLimit(1)
                Text(state.currentExercise ?? "Finish when ready")
                    .font(compact ? .headline : .title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let next = state.nextSet {
                    Text(next)
                        .font(.system(compact ? .subheadline : .title3, weight: .heavy).width(.compressed))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                // A live timer's ideal width is as wide as it can get, so sizing
                // this column to fit (`fixedSize`) pushed everything else out of
                // the banner and left it black. A hidden figure sets the width
                // instead, and the timer draws inside it.
                Text(resting ? "00:00" : "0:00:00")
                    .hidden()
                    .overlay(alignment: .trailing) {
                        TimerText(state: state)
                            .foregroundStyle(resting ? ember : .primary)
                            .contentTransition(.numericText(countsDown: resting))
                    }
                    .font(.system(timerSize, weight: .heavy).width(.compressed))
                    .monospacedDigit()
                    .lineLimit(1)
                Text(resting ? "rest" : state.elapsedOrigin == nil ? "paused" : "elapsed")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .fixedSize()
        }
    }
}

/// One tick per set, lit as it's done. Past a couple of dozen sets the ticks
/// would be slivers, so it falls back to a plain bar.
private struct SetTicks: View {
    @Environment(\.ember) private var ember
    let done: Int
    let total: Int

    var body: some View {
        if total > 0 && total <= 24 {
            HStack(spacing: 3) {
                ForEach(0..<total, id: \.self) { i in
                    Capsule()
                        .fill(i < done ? AnyShapeStyle(ember) : AnyShapeStyle(.quaternary))
                        .frame(height: 5)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(done) of \(total) sets done")
        } else {
            ProgressView(value: Double(done), total: Double(max(total, 1))).tint(ember)
        }
    }
}

/// The two moments you reach for the phone between sets, as buttons that work
/// without unlocking: tick off the set you just did, or deal with the rest timer.
/// Sized to their labels, to sit beside the set ticks.
private struct ActionRow: View {
    @Environment(\.ember) private var ember
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            if state.isResting {
                Button(intent: AddRestIntent()) {
                    Label("30s", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .tint(.primary)
                Button(intent: SkipRestIntent()) {
                    Label("Skip", systemImage: "forward.end.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(ember)
                .foregroundStyle(.black)
            } else if state.elapsedOrigin == nil {
                Button(intent: TogglePauseIntent()) {
                    Label("Resume", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(ember)
                .foregroundStyle(.black)
            } else if state.currentExercise != nil {
                Button(intent: TogglePauseIntent()) {
                    Label("Pause", systemImage: "pause.fill").labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .tint(.primary)
                Button(intent: CompleteNextSetIntent()) {
                    Label("Done", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(ember)
                .foregroundStyle(.black)
                .accessibilityLabel(state.nextSet.map { "Done, \($0)" } ?? "Done set")
            }
        }
        .font(.subheadline.weight(.bold))
        .controlSize(.small)
        .buttonBorderShape(.capsule)
    }
}
