import AppKit
import SwiftUI
import TurboFieldfareAppCore

public enum TurboFieldfareMacTheme {
    public static let accentNSColor = NSColor(
        srgbRed: 106.0 / 255.0,
        green: 186.0 / 255.0,
        blue: 113.0 / 255.0,
        alpha: 1)

    public static let accentColor = Color(nsColor: accentNSColor)
}

/// The subset of macOS text styles this app draws with. macOS ignores
/// `dynamicTypeSize`, so the styles carry their own point sizes and the app
/// multiplies them by `AppTextSize.scale` instead.
public enum AppFontStyle: Sendable {
    case caption2
    case caption
    case callout
    case body
    case headline
    case title2
    case title
    case largeTitle

    /// Point sizes and weights as reported by `NSFont.preferredFont(forTextStyle:)`.
    var basePointSize: CGFloat {
        switch self {
        case .caption2, .caption: return 10
        case .callout: return 12
        case .body, .headline: return 13
        case .title2: return 17
        case .title: return 22
        case .largeTitle: return 26
        }
    }

    var baseWeight: Font.Weight {
        self == .headline ? .semibold : .regular
    }

    public func font(scale: Double, design: Font.Design = .default) -> Font {
        .system(size: basePointSize * scale, weight: baseWeight, design: design)
    }
}

public extension EnvironmentValues {
    /// Multiplier applied to every `appFont` point size. 1.0 is the macOS default.
    @Entry var appTextScale: Double = 1.0
}

private struct AppFontModifier: ViewModifier {
    @Environment(\.appTextScale) private var scale
    let style: AppFontStyle
    let design: Font.Design
    let transform: @Sendable (Font) -> Font

    func body(content: Content) -> some View {
        content.font(transform(style.font(scale: scale, design: design)))
    }
}

public extension View {
    /// Scaled replacement for `.font(...)`. The trailing closure applies the
    /// chained `Font` modifiers a call site would otherwise write inline, for
    /// example `.appFont(.caption) { $0.monospacedDigit() }`.
    func appFont(_ style: AppFontStyle,
                 design: Font.Design = .default,
                 _ transform: @escaping @Sendable (Font) -> Font = { $0 }) -> some View {
        modifier(AppFontModifier(style: style, design: design, transform: transform))
    }
}
