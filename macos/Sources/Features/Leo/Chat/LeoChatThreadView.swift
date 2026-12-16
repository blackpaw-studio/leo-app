import AppKit
import Combine
import LeoKit
import SwiftUI

/// The scrolling thread, oldest at the top; it stays on the newest message
/// unless the reader scrolled up (`LeoChatScrollPin`), and pages older ones
/// in on request.
struct LeoChatThreadView: View {
    @ObservedObject var chat: LeoChatPaneModel
    /// The scroll bar style to lay out for; nil follows the system setting.
    var scrollerStyle: NSScroller.Style?
    /// Space kept clear above the first message, for what the pane draws over
    /// the thread's top edge (the live terminal strip).
    var topInset: CGFloat = 0
    @State private var systemScrollerStyle = NSScroller.preferredScrollerStyle
    @State private var pin = LeoChatScrollPin()
    /// Bumped to scroll to the newest message a second time, after layout.
    /// The scroll from inside the preference callback runs mid-layout: it
    /// opens a thread on its newest message, but on macOS 26.2 it can land on
    /// the previous layout's geometry and do nothing when the LazyVStack
    /// re-estimates its height after a change (the strip opening), leaving a
    /// reader who was at the bottom a screenful short. `onChange` runs in the
    /// next update, after layout.
    @State private var bottomRequests = 0
    /// What "Today" means in the time headers; refreshed at midnight and on a time-zone change.
    @State private var now = Date()

    private static let contentPadding: CGFloat = 12
    private static let bottomID = "leo-chat-bottom"
    private static let scrollSpace = "leo-chat-scroll"

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        olderMessages
                        ForEach(chat.transcriptRows) { transcriptRow in
                            row(for: transcriptRow.item).padding(.top, transcriptRow.spacingAbove)
                        }
                        Color.clear.frame(height: 1).id(Self.bottomID)
                    }
                    .padding(EdgeInsets(top: Self.contentPadding + topInset, leading: Self.contentPadding, bottom: Self.contentPadding, trailing: Self.contentPadding))
                    .frame(width: Self.messagesWidth(in: viewport.size.width, scrollerStyle: scrollerStyle ?? systemScrollerStyle))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(metricsReader(viewport: viewport.size))
                }
                .coordinateSpace(name: Self.scrollSpace)
                .overlay { emptyState }
                .onPreferenceChange(LeoChatScrollMetricsKey.self) { metrics in
                    guard let metrics else { return }
                    let step = pin.measured(metrics)
                    pin = step.pin
                    if step.scrollToBottom {
                        proxy.scrollTo(Self.bottomID, anchor: .bottom)
                        bottomRequests += 1
                    }
                }
                .onChange(of: bottomRequests) { _ in proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                .onReceive(Self.dayChanges) { _ in now = Date() }
                .onReceive(Self.scrollerStyleChanges) { _ in systemScrollerStyle = NSScroller.preferredScrollerStyle }
                .onChange(of: chat.agent) { _ in pin = pin.reset() }
                .onChange(of: chat.timeline.taskFilter) { _ in pin = pin.reset() }
            }
        }
    }

    private static let dayChanges = NotificationCenter.default
        .publisher(for: .NSCalendarDayChanged)
        .merge(with: NotificationCenter.default.publisher(for: NSNotification.Name.NSSystemTimeZoneDidChange))

    /// A mouse plugged in or out, or the "Show scroll bars" setting changed.
    private static let scrollerStyleChanges = NotificationCenter.default
        .publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)

    /// How wide the messages lay out in a thread `viewportWidth` wide. A
    /// legacy vertical scroller takes its width out of the scroll view and
    /// hides itself whenever the messages fit, so following the width it
    /// leaves would make the messages' width depend on their own height. The
    /// LazyVStack's height at a new width is partly an estimate, and showing
    /// the scroller could make them fit, hiding it overflow again, every
    /// runloop turn (a 100% CPU hang). Reserving the scroller's width whether
    /// it shows or not keeps one width. An overlay scroller floats over the
    /// messages and takes nothing.
    static func messagesWidth(in viewportWidth: CGFloat, scrollerStyle: NSScroller.Style) -> CGFloat {
        let reserved = scrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return max(0, viewportWidth - reserved)
    }

    @ViewBuilder private func row(for item: LeoChatTranscript.Item) -> some View {
        switch item {
        case .timeHeader(let date, _): LeoChatTimeHeader(date: date, now: now)
        case .message(let message, let position): LeoChatMessageRow(message: message, position: position, chat: chat)
        }
    }

    /// Reports where the content sits in the scroll view; `viewport` is
    /// part of the value so a viewport-only resize reports too.
    private func metricsReader(viewport: CGSize) -> some View {
        GeometryReader { content in
            let frame = content.frame(in: .named(Self.scrollSpace))
            Color.clear.preference(
                key: LeoChatScrollMetricsKey.self,
                value: LeoChatScrollMetrics(contentMinY: frame.minY, contentHeight: frame.height, viewport: viewport)
            )
        }
    }

    @ViewBuilder private var olderMessages: some View {
        if chat.isLoadingOlder {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.bottom, LeoChatTranscript.groupSpacing)
        } else if chat.timeline.hasMore {
            Button("Load Earlier Messages") { Task { await chat.loadOlder() } }
                .buttonStyle(.link)
                .frame(maxWidth: .infinity)
                .padding(.bottom, LeoChatTranscript.groupSpacing)
        }
    }

    @ViewBuilder private var emptyState: some View {
        if chat.timeline.messages.isEmpty {
            if chat.isLoading {
                ProgressView()
            } else if let error = chat.loadError {
                VStack(spacing: 8) {
                    Text("Couldn't load messages").font(.headline)
                    Text(error).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Retry") { Task { await chat.retry() } }
                }
                .padding(24)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "bubble.left.and.bubble.right").font(.largeTitle).foregroundStyle(.tertiary)
                    Text(chat.timeline.taskFilter == nil ? "No messages yet" : "No cards for this task").foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct LeoChatScrollMetricsKey: PreferenceKey {
    static let defaultValue: LeoChatScrollMetrics? = nil

    static func reduce(value: inout LeoChatScrollMetrics?, nextValue: () -> LeoChatScrollMetrics?) {
        value = nextValue() ?? value
    }
}
