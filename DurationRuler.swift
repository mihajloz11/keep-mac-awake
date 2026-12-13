import AppKit
import SwiftUI

struct DurationRuler: View {
    static let range = 1...120
    static let spacing: CGFloat = 8

    @Binding var minutes: Double
    @Binding var adjusting: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let shape = Capsule(style: .continuous)

            shape.fill(Color(red: 0.075, green: 0.08, blue: 0.10))
                .overlay {
                    RulerTicks(minutes: minutes, magnify: !reduceMotion)
                        .animation(
                            reduceMotion || adjusting ? nil : .spring(.snappy(duration: 0.28, extraBounce: 0.08)),
                            value: minutes
                        )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .mask {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0.02),
                                .init(color: .white, location: 0.20),
                                .init(color: .white, location: 0.80),
                                .init(color: .clear, location: 0.98),
                            ], startPoint: .leading, endPoint: .trailing)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .top) {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 3, height: 30)
                        .shadow(color: Color.accentColor.opacity(0.6), radius: 4)
                        .padding(.top, 4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .overlay {
                    shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .clipShape(shape)
                .overlay { RulerInput(minutes: $minutes, adjusting: $adjusting) }
        }
        .frame(height: 56)
    }

}

// animatable so the lens around the marker follows the spring
private struct RulerTicks: View, Animatable {
    var minutes: Double
    var magnify: Bool

    var animatableData: Double {
        get { minutes }
        set { minutes = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let spacing = DurationRuler.spacing
            let range = DurationRuler.range
            let center = size.width / 2
            let lens: Double = magnify ? 1 : 0
            let visible = Double(center / spacing) + 2
            let first = max(range.lowerBound, Int((minutes - visible).rounded(.down)))
            let last = min(range.upperBound, Int((minutes + visible).rounded(.up)))
            guard first <= last else { return }

            for minute in first...last {
                let dx = (Double(minute) - minutes) * spacing
                // spread stays monotonic below ~0.4
                let u = dx / (spacing * 4)
                let x = center + dx * (1 + 0.35 * lens * exp(-u * u))
                let d = (x - center) / (spacing * 3)
                let lift = lens * exp(-d * d)

                let labeled = minute == range.lowerBound || minute.isMultiple(of: 15)
                let medium = minute.isMultiple(of: 5)
                let baseHeight: Double = labeled ? 18 : medium ? 13 : 8
                let baseOpacity: Double = labeled ? 0.62 : medium ? 0.42 : 0.24
                let height = baseHeight * (1 + 0.8 * lift)
                let width = 1.5 + 1.0 * lift
                let mark = Path(
                    roundedRect: CGRect(x: x - width / 2, y: 33 - height, width: width, height: height),
                    cornerRadius: width / 2
                )
                context.fill(mark, with: .color(.white.opacity(baseOpacity + (0.95 - baseOpacity) * lift)))

                if labeled {
                    let label = minute.isMultiple(of: 60) ? "\(minute / 60)h" : "\(minute)"
                    context.draw(
                        Text(label)
                            .font(.system(size: 9 + 4 * lift, weight: lift > 0.5 ? .semibold : .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5 + 0.5 * lift)),
                        at: CGPoint(x: x, y: 45 + 1.5 * lift)
                    )
                }
            }
        }
    }
}

private struct RulerInput: NSViewRepresentable {
    @Binding var minutes: Double
    @Binding var adjusting: Bool

    func makeNSView(context: Context) -> RulerControl {
        RulerControl()
    }

    func updateNSView(_ view: RulerControl, context: Context) {
        view.minutes = minutes
        view.onChange = { value, isAdjusting in
            adjusting = isAdjusting
            minutes = value
        }
    }
}

final class RulerControl: NSView {
    var minutes = 30.0
    var onChange: ((Double, Bool) -> Void)?
    private var previousX: CGFloat = 0
    private var didDrag = false
    private var settleScroll: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Duration")
        setAccessibilityMinValue(DurationRuler.range.lowerBound)
        setAccessibilityMaxValue(DurationRuler.range.upperBound)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    // panel is movable by background, the ruler drag must not move it
    override var mouseDownCanMoveWindow: Bool { false }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        settleScroll?.cancel()
        window?.makeFirstResponder(self)
        previousX = convert(event.locationInWindow, from: nil).x
        didDrag = false
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        setMinutes(minutes + (previousX - x) / DurationRuler.spacing, adjusting: true)
        previousX = x
        didDrag = true
    }

    override func mouseUp(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        let clickedOffset = didDrag ? 0 : (x - bounds.midX) / DurationRuler.spacing
        setMinutes(minutes + clickedOffset, adjusting: false)
        NSCursor.openHand.set()
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaX
        guard delta != 0 else {
            super.scrollWheel(with: event)
            return
        }
        settleScroll?.cancel()
        setMinutes(minutes - delta / DurationRuler.spacing, adjusting: true)

        // wait for trackpad momentum before snapping
        let settle = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.setMinutes(self.minutes, adjusting: false)
        }
        settleScroll = settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10, execute: settle)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: setMinutes(minutes - 1, adjusting: false)
        case 124: setMinutes(minutes + 1, adjusting: false)
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityValue() -> Any? {
        NSNumber(value: minutes.rounded())
    }

    override func accessibilityValueDescription() -> String? {
        let value = Int(minutes.rounded())
        return value == 1 ? "1 minute" : "\(value) minutes"
    }

    override func setAccessibilityValue(_ value: Any?) {
        if let number = value as? NSNumber {
            setMinutes(number.doubleValue, adjusting: false)
        }
    }

    override func accessibilityPerformIncrement() -> Bool {
        setMinutes(minutes + 1, adjusting: false)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        setMinutes(minutes - 1, adjusting: false)
        return true
    }

    private func setMinutes(_ value: Double, adjusting: Bool) {
        guard value.isFinite else { return }
        let target = adjusting ? value : value.rounded()
        let range = DurationRuler.range
        let previousMinute = minutes.rounded()
        minutes = min(Double(range.upperBound), max(Double(range.lowerBound), target))
        if minutes.rounded() != previousMinute {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        onChange?(minutes, adjusting)
        if !adjusting, minutes != previousMinute {
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
}
