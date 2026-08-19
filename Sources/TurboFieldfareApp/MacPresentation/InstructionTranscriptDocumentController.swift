import AppKit
import Foundation
import TurboFieldfareDecodeProtocol

@MainActor
public final class InstructionTranscriptDocumentController {
    public enum Mutation: Equatable {
        case none
        case rebuilt
        case appended
        case finalized
    }

    public struct UpdateResult {
        public let mutation: Mutation
        public let assistantRange: NSRange

        public init(mutation: Mutation, assistantRange: NSRange) {
            self.mutation = mutation
            self.assistantRange = assistantRange
        }
    }

    public private(set) var prompt = ""
    public private(set) var response = ""
    public private(set) var history: [ChatTurn] = []
    public private(set) var isFinalized = false
    public private(set) var showsPrefillPlaceholder = false
    public private(set) var assistantRange = NSRange(location: 0, length: 0)
    private var prefillPlaceholderRange: NSRange?
    private var prefillDotCount = 0

    private var renderer: ResponseMarkdownRenderer
    private var pendingRebuild = false

    public init(renderer: ResponseMarkdownRenderer = ResponseMarkdownRenderer()) {
        self.renderer = renderer
    }

    private func scaled(_ value: CGFloat) -> CGFloat { value * CGFloat(renderer.scale) }

    /// Adopt a new Text Size. The transcript is fully rebuilt on the next
    /// `synchronize` so already-drawn text picks up the new metrics.
    public func setScale(_ scale: Double) {
        guard renderer.scale != scale else { return }
        renderer = ResponseMarkdownRenderer(scale: scale)
        pendingRebuild = true
    }

    public static func clampedRanges(
        _ ranges: [NSRange],
        toLength length: Int
    ) -> [NSRange] {
        ranges.map { range in
            let location = min(max(range.location, 0), length)
            let available = max(0, length - location)
            return NSRange(location: location, length: min(max(range.length, 0), available))
        }
    }

    public static func shouldScrollToBottom(
        wasAtBottom: Bool,
        mutation: Mutation
    ) -> Bool {
        wasAtBottom || mutation == .finalized
    }

    public static func shouldRunPrefillAnimation(
        response: String,
        isTerminal: Bool,
        requested: Bool
    ) -> Bool {
        requested && response.isEmpty && !isTerminal
    }

    @discardableResult
    public func synchronize(
        storage: NSMutableAttributedString,
        prompt: String,
        response: String,
        isTerminal: Bool,
        showsPrefillPlaceholder: Bool = false,
        history: [ChatTurn] = []
    ) -> UpdateResult {
        let responseChanged = response != self.response
        let displaysPrefillPlaceholder = Self.shouldRunPrefillAnimation(
            response: response,
            isTerminal: isTerminal,
            requested: showsPrefillPlaceholder)
        let needsRebuild = pendingRebuild
            || prompt != self.prompt
            || history != self.history
            || !response.hasPrefix(self.response)
            || (isFinalized && !isTerminal)
            || displaysPrefillPlaceholder != self.showsPrefillPlaceholder

        var mutation: Mutation = .none
        if needsRebuild
            || storage.length == 0
                && (!prompt.isEmpty || !response.isEmpty || displaysPrefillPlaceholder
                    || !history.isEmpty) {
            rebuild(
                storage: storage,
                prompt: prompt,
                response: response,
                showsPrefillPlaceholder: displaysPrefillPlaceholder,
                history: history)
            pendingRebuild = false
            mutation = .rebuilt
        } else if response.count > self.response.count {
            let delta = String(response.dropFirst(self.response.count))
            storage.append(NSAttributedString(
                string: delta,
                attributes: responseAttributes()))
            assistantRange.length += (delta as NSString).length
            mutation = .appended
        }

        self.prompt = prompt
        self.response = response
        self.history = history
        self.showsPrefillPlaceholder = displaysPrefillPlaceholder

        if isTerminal && (!isFinalized || responseChanged) {
            let rendered = renderer.render(response).attributedString
            storage.replaceCharacters(in: assistantRange, with: rendered)
            assistantRange.length = rendered.length
            isFinalized = true
            mutation = .finalized
        } else if !isTerminal {
            isFinalized = false
        }

        return UpdateResult(mutation: mutation, assistantRange: assistantRange)
    }

    @discardableResult
    public func advancePrefillAnimation(
        storage: NSMutableAttributedString
    ) -> Bool {
        guard showsPrefillPlaceholder, var range = prefillPlaceholderRange else {
            return false
        }
        prefillDotCount = (prefillDotCount + 1) % 4
        let replacement = NSAttributedString(
            string: Self.prefillPlaceholder(dotCount: prefillDotCount),
            attributes: prefillPlaceholderAttributes())
        storage.replaceCharacters(in: range, with: replacement)
        range.length = replacement.length
        prefillPlaceholderRange = range
        return true
    }

    private func rebuild(
        storage: NSMutableAttributedString,
        prompt: String,
        response: String,
        showsPrefillPlaceholder: Bool,
        history: [ChatTurn] = []
    ) {
        let document = NSMutableAttributedString()
        // Completed turns render as finished markdown; only the live exchange
        // below them streams, so the append fast path still applies to it.
        for turn in history {
            switch turn.role {
            case .user:
                document.append(NSAttributedString(
                    string: "You\n",
                    attributes: userLabelAttributes()))
                document.append(NSAttributedString(
                    string: turn.content,
                    attributes: promptAttributes()))
                document.append(NSAttributedString(
                    string: "\n\n",
                    attributes: promptAttributes()))
            case .assistant:
                document.append(NSAttributedString(
                    string: "Answer\n",
                    attributes: assistantLabelAttributes()))
                document.append(renderer.render(turn.content).attributedString)
                document.append(NSAttributedString(
                    string: "\n\n",
                    attributes: responseAttributes()))
            }
        }
        if !prompt.isEmpty {
            document.append(NSAttributedString(
                string: "You\n",
                attributes: userLabelAttributes()))
            document.append(NSAttributedString(
                string: prompt,
                attributes: promptAttributes()))
            document.append(NSAttributedString(
                string: "\n\n",
                attributes: promptAttributes()))
        }
        document.append(NSAttributedString(
            string: "Answer\n",
            attributes: assistantLabelAttributes()))
        assistantRange = NSRange(location: document.length, length: 0)
        document.append(NSAttributedString(
            string: response,
            attributes: responseAttributes()))
        assistantRange.length = (response as NSString).length
        prefillDotCount = 0
        prefillPlaceholderRange = nil
        if showsPrefillPlaceholder {
            let placeholder = NSAttributedString(
                string: Self.prefillPlaceholder(dotCount: prefillDotCount),
                attributes: prefillPlaceholderAttributes())
            prefillPlaceholderRange = NSRange(
                location: document.length,
                length: placeholder.length)
            document.append(placeholder)
        }
        storage.setAttributedString(document)
        isFinalized = false
    }

    private func userLabelAttributes() -> [NSAttributedString.Key: Any] {
        labelAttributes(color: .secondaryLabelColor)
    }

    private func assistantLabelAttributes() -> [NSAttributedString.Key: Any] {
        labelAttributes(color: TurboFieldfareMacTheme.accentNSColor)
    }

    private func labelAttributes(
        color: NSColor
    ) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = scaled(5)
        return [
            .font: NSFont.systemFont(
                ofSize: scaled(NSFont.smallSystemFontSize),
                weight: .semibold),
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
    }

    private func promptAttributes() -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = scaled(3)
        return [
            .font: NSFont.systemFont(ofSize: scaled(NSFont.systemFontSize)),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ]
    }

    private func responseAttributes() -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = scaled(3)
        style.paragraphSpacing = scaled(6)
        return [
            .font: NSFont.systemFont(ofSize: scaled(NSFont.systemFontSize)),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ]
    }

    private func prefillPlaceholderAttributes() -> [NSAttributedString.Key: Any] {
        var attributes = responseAttributes()
        attributes[.foregroundColor] = NSColor.secondaryLabelColor
        return attributes
    }

    private static func prefillPlaceholder(dotCount: Int) -> String {
        "Processing your prompt" + String(repeating: ".", count: dotCount)
    }
}
