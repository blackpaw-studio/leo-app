import AppKit
import Combine
import LeoKit

/// The Agent tab's summary (IDE layouts, step 13b): `· <activity>` after the
/// title, the agent's line from the sidebar ("Running tests…"), so a
/// collapsed drawer still says what the agent is doing.
@MainActor final class LeoAgentActivitySummaryView: NSView, LeoAgentPaneSummaryView {
    private let label = NSTextField(labelWithString: "")
    private var subscription: AnyCancellable?
    /// Told when the text (so the width) changes, for the tab bar's fit.
    var onChange: () -> Void = {}

    init(lines: AnyPublisher<String?, Never>) {
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityElement(false)
        addSubview(label)
        subscription = lines
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.show($0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Measured from the string and font, as `LeoDrawerSummaryView` does.
    var summaryWidth: CGFloat {
        guard !label.stringValue.isEmpty else { return 0 }
        let text = NSAttributedString(string: label.stringValue, attributes: [.font: label.font as Any])
        return ceil(text.size().width) + 4
    }
    var summaryHeight: CGFloat { ceil(label.intrinsicContentSize.height) }

    override func layout() {
        super.layout()
        let height = summaryHeight
        label.frame = NSRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
    }

    private func show(_ line: String?) {
        let text = line.map { "· \($0)" } ?? ""
        guard text != label.stringValue else { return }
        label.stringValue = text
        toolTip = line
        needsLayout = true
        onChange()
    }
}

/// The agent's activity line, as its sidebar row's detail line reads.
extension LeoSidebarModel {
    func activityLines(for identity: LeoAgentIdentity) -> AnyPublisher<String?, Never> {
        $snapshots
            .map { snapshots in
                snapshots[identity.host]?.rows.first { $0.name == identity.name }
                    .map { LeoAgentRowPresentation(row: $0, error: nil).detail.text }
            }
            .eraseToAnyPublisher()
    }
}
