/// Interface text scale. macOS has no Dynamic Type, so the app resolves its own
/// point sizes from this multiplier; see `AppFontStyle`.
public enum AppTextSize: Int, CaseIterable, Codable, Sendable, Identifiable {
    case standard = 100
    case medium = 125
    case large = 150
    case extraLarge = 175
    case maximum = 200

    public var id: Int { rawValue }

    public var scale: Double { Double(rawValue) / 100.0 }

    public var settingsLabel: String {
        switch self {
        case .maximum: return "200%, Default"
        default: return "\(rawValue)%"
        }
    }
}
