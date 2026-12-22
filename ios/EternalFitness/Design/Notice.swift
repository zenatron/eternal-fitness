import SwiftUI

/// One short message about something that just happened, with at most one
/// thing to do about it: "Couldn't delete Push day · Try again", "Set
/// removed · Undo". Everything that can fail out of sight says so here.
@Observable
final class Notices {
    struct Notice: Identifiable {
        enum Kind { case info, problem }
        let id = UUID()
        let text: String
        let kind: Kind
        var action: (label: String, run: () -> Void)?
    }

    private(set) var current: Notice?
    private var hide: Task<Void, Never>?

    func undo(_ text: String, _ run: @escaping () -> Void) {
        show(Notice(text: text, kind: .info, action: ("Undo", run)))
    }

    func say(_ text: String) { show(Notice(text: text, kind: .info)) }

    /// `text` says what didn't happen; the reason follows it.
    func problem(_ text: String, _ error: Error, retry: (() -> Void)? = nil) {
        // Cancelled means the screen went away, not that anything went wrong.
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        show(Notice(text: "\(text) \(error.localizedDescription)", kind: .problem, action: retry.map { ("Try again", $0) }))
    }

    func dismiss() { current = nil; hide?.cancel() }

    private func show(_ notice: Notice) {
        hide?.cancel()
        current = notice
        AccessibilityNotification.Announcement(notice.text + (notice.action.map { ". \($0.label) available" } ?? "")).post()
        // Long enough to read and reach; VoiceOver needs time to get there.
        let seconds: Double = UIAccessibility.isVoiceOverRunning ? 30 : notice.action == nil ? 5 : 8
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, self?.current?.id == notice.id { self?.current = nil }
        }
    }
}

struct NoticeBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let notices = model.notices
        ZStack {
            if let notice = notices.current {
                HStack(spacing: Space.m) {
                    if notice.kind == .problem {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.award).accessibilityHidden(true)
                    }
                    Text(notice.text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    if let action = notice.action {
                        Button(action.label) { notices.dismiss(); action.run() }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                    }
                }
                .padding(.leading, Space.l)
                .padding(.trailing, Space.m)
                .padding(.vertical, notice.action == nil ? Space.m : Space.xs)
                .glassEffect(.regular.tint(Theme.background.opacity(0.72)), in: .rect(cornerRadius: Radius.card, style: .continuous))
                .onTapGesture { notices.dismiss() }
                .id(notice.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: notices.current?.id)
    }
}

extension View {
    /// Shows the app's notices at the bottom of this screen, above its bars.
    func showsNotices() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            NoticeBar().padding(.horizontal).padding(.bottom, Space.s)
        }
    }
}
