import CoreGraphics
import SwiftUI

enum HardwareTheme {
    static let canvas = Color(white: 0.055)
    static let card = Color(white: 0.085)
    static let control = Color(white: 0.135)
    static let border = Color(white: 0.23)
    static let track = Color(white: 0.36)
    static let secondary = Color(white: 0.72)
    static let title = Color.white

    static let heading = Font.system(size: 15, weight: .semibold)
    static let label = Font.system(size: 13, weight: .medium)
    static let action = Font.system(size: 12, weight: .medium)
    static let detail = Font.system(size: 12)
    static let inset: CGFloat = 12
    static let gap: CGFloat = 8
    static let row: CGFloat = 28
    static let radius: CGFloat = 10
}

struct HardwareCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HardwareTheme.gap) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(HardwareTheme.inset)
            .background(HardwareTheme.card, in: RoundedRectangle(cornerRadius: HardwareTheme.radius))
            .overlay {
                RoundedRectangle(cornerRadius: HardwareTheme.radius)
                    .strokeBorder(HardwareTheme.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

struct HardwareButtonStyle: ButtonStyle {
    var selected = false
    var bordered = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        configuration.label
            .font(HardwareTheme.action)
            .foregroundStyle(selected ? HardwareTheme.canvas : HardwareTheme.title)
            .padding(.horizontal, 8)
            .frame(minWidth: HardwareTheme.row, minHeight: HardwareTheme.row)
            .background(selected ? HardwareTheme.title : (bordered ? HardwareTheme.control : .clear), in: shape)
            .overlay {
                if bordered && !selected {
                    shape.strokeBorder(HardwareTheme.border, lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.5 : (configuration.isPressed ? 0.7 : 1))
    }
}

struct HardwareToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: HardwareTheme.gap) {
                configuration.label
                Spacer(minLength: HardwareTheme.gap)
                Capsule()
                    .fill(configuration.isOn ? HardwareTheme.title : HardwareTheme.track)
                    .frame(width: 34, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? HardwareTheme.canvas : HardwareTheme.title)
                            .frame(width: 14, height: 14)
                            .padding(3)
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isOn)
            }
            .frame(minHeight: HardwareTheme.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct InlineNote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(HardwareTheme.detail)
            .foregroundStyle(HardwareTheme.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
