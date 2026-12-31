import CoreGraphics
import StudioPairCore
import SwiftUI

struct LevelSlider: View {
    let title: String
    @Binding var value: Float
    var centered = false
    @FocusState private var focused: Bool

    private var range: ClosedRange<Float> { centered ? BalanceTrim.range : 0...1 }
    private var step: Float { centered ? BalanceTrim.step : 0.01 }
    private var fraction: CGFloat {
        CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    private var readout: String {
        if centered { return BalanceTrim(value).formatted }
        return "\(Int((VolumeMath.clamp(value) * 100).rounded()))%"
    }

    var body: some View {
        HStack(spacing: HardwareTheme.gap) {
            GeometryReader { geometry in
                let travel = max(geometry.size.width - 14, 0)
                let position = fraction * travel
                let start = centered ? travel / 2 : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(HardwareTheme.track).frame(height: 4)
                    Capsule()
                        .fill(HardwareTheme.title)
                        .frame(width: abs(position - start), height: 4)
                        .offset(x: min(position, start) + 7)
                    if centered {
                        Rectangle().fill(HardwareTheme.secondary)
                            .frame(width: 1, height: 12)
                            .offset(x: start + 6.5)
                    }
                    Circle()
                        .fill(HardwareTheme.title)
                        .frame(width: 14, height: 14)
                        .offset(x: position)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    guard travel > 0 else { return }
                    focused = true
                    let progress = min(max((drag.location.x - 7) / travel, 0), 1)
                    value = range.lowerBound + Float(progress) * (range.upperBound - range.lowerBound)
                })
            }
            .frame(height: HardwareTheme.row)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(HardwareTheme.secondary, lineWidth: 1)
                        .padding(.horizontal, -3)
                        .allowsHitTesting(false)
                }
            }
            .onKeyPress(.leftArrow) {
                value = max(range.lowerBound, value - step)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                value = min(range.upperBound, value + step)
                return .handled
            }
            .accessibilityRepresentation {
                Slider(value: $value, in: range, step: step, label: { Text(title) })
                    .accessibilityValue(Text(readout))
            }
            Text(readout)
                .monospacedDigit()
                .frame(width: centered ? 58 : 42, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

struct SegmentedModeSwitch<Value: Hashable & Sendable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                Button(option.1) { selection = option.0 }
                    .buttonStyle(HardwareButtonStyle(selected: selection == option.0, bordered: false))
                    .accessibilityLabel(Text("\(title), \(option.1)"))
                    .accessibilityAddTraits(selection == option.0 ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(2)
        .background(HardwareTheme.control, in: RoundedRectangle(cornerRadius: 8))
    }
}
