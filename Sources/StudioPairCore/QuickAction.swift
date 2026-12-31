/// Command-number equivalents are scoped to the main popover.
public enum QuickAction: Character, CaseIterable, Sendable {
    case toggleMode = "1"
    case swap = "2"
    case testLeft = "3"
    case testRight = "4"

    public var hint: String { "⌘\(rawValue)" }

    public enum Command: Equatable, Sendable {
        case setMode(AudioPairMode)
        case swap
        case testTone(TestToneSide)
    }

    /// A nil mode leaves audio off or paused until the user explicitly selects a mode.
    public func command(mode: AudioPairMode?, isPaired: Bool, canTest: Bool) -> Command? {
        guard let mode else { return nil }
        switch self {
        case .toggleMode: return .setMode(mode == .stereo ? .mirror : .stereo)
        case .swap: return isPaired ? .swap : nil
        case .testLeft: return canTest ? .testTone(.left) : nil
        case .testRight: return canTest ? .testTone(.right) : nil
        }
    }
}
