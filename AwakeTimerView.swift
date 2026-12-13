import SwiftUI

struct AwakeTimerView: View {
    @ObservedObject var app: AwakeApp
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rulerMinutes = 30.0
    @State private var adjustingDuration = false
    @State private var customDuration = false
    @State private var hours = "0"
    @State private var minutes = "45"
    @State private var pulse = 0

    private var duration: TimeInterval? {
        if !customDuration { return rulerMinutes.rounded() * 60 }
        guard let hours = Int(hours.trimmingCharacters(in: .whitespaces)),
              let minutes = Int(minutes.trimmingCharacters(in: .whitespaces)),
              hours >= 0, minutes >= 0 else { return nil }
        let seconds = Double(hours) * 3600 + Double(minutes) * 60
        guard seconds > 0, Int(exactly: seconds) != nil else { return nil }
        return seconds
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            timeDisplay

            durationControls

            Button {
                guard let duration else { return }
                changeSession(true, duration: duration)
            } label: {
                Text(app.status.countdown == nil ? "Start Timer" : "Restart Timer")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(duration == nil)

            HStack(spacing: 16) {
                if !app.status.active || app.status.countdown != nil {
                    Button("Until Turned Off") { changeSession(true) }
                }
                if app.status.active {
                    Button("Turn Off") { changeSession(false) }
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .frame(minHeight: 412)
        .frame(width: 382)
        .background { glow }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(appName)
                .font(.system(.title2, weight: .semibold))
            Text(app.closedLidAvailable ? "Works with the lid open or closed" : "Works with the lid open")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var durationControls: some View {
        VStack(spacing: 8) {
            if app.status.active {
                HStack {
                    Text("Next timer")
                    Spacer()
                    Text(duration.map(timeText) ?? "–").monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if customDuration {
                HStack(spacing: 10) {
                    timeField("Hours", text: $hours)
                    timeField("Minutes", text: $minutes)
                }
                if duration == nil {
                    Text("Enter a duration longer than zero.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                DurationRuler(minutes: $rulerMinutes, adjusting: $adjustingDuration)
            }

            HStack(spacing: 6) {
                ForEach([15, 30, 60, 120], id: \.self) { minutes in
                    Button(minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h") {
                        rulerMinutes = Double(minutes)
                        customDuration = false
                    }
                    .tint(!customDuration && rulerMinutes.rounded() == Double(minutes) ? .accentColor : .secondary)
                    .accessibilityLabel(durationLabel(minutes))
                }
                Spacer(minLength: 8)
                Button(customDuration ? "Use Dial" : "Custom…") { customDuration.toggle() }
            }
            .controlSize(.small)
        }
    }

    private enum Phase: Hashable { case idle, running, indefinite }

    private var phase: Phase {
        if app.status.countdown != nil { return .running }
        return app.status.active ? .indefinite : .idle
    }

    private var timeDisplay: some View {
        VStack(spacing: 10) {
            statusPill

            Group {
                if let countdown = app.status.countdown {
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        let remaining = countdown.remaining(at: timeline.date)
                        VStack(spacing: 10) {
                            clockDigits(remaining)
                            progressBar(remaining / countdown.duration)
                            caption("Ends at " + countdown.deadline.formatted(date: .omitted, time: .shortened))
                        }
                    }
                } else if app.status.active {
                    VStack(spacing: 10) {
                        Image(systemName: "infinity")
                            .font(.system(size: 50, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.accentColor.gradient)
                            .symbolEffect(.breathe, isActive: !reduceMotion)
                            .frame(height: 64)
                        caption("Awake until you turn it off")
                    }
                } else {
                    VStack(spacing: 10) {
                        durationDigits(duration)
                        caption(customDuration ? "Custom duration" : "Drag the scale to choose")
                    }
                }
            }
            .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace).combined(with: .scale(scale: 0.94)))
            .id(phase)
        }
        .frame(maxWidth: .infinity, minHeight: 152)
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: phase)
        .accessibilityElement(children: .combine)
    }

    private var statusPill: some View {
        let on = app.status.active
        return HStack(spacing: 6) {
            Circle()
                .fill(on ? Color.green : Color.secondary.opacity(0.6))
                .frame(width: 7, height: 7)
                .phaseAnimator(on && !reduceMotion ? [1.0, 0.35] : [1.0]) { dot, opacity in
                    dot.opacity(opacity)
                } animation: { _ in .easeInOut(duration: 1.1) }
            Text(on ? "Awake" : "Off")
                .font(.system(size: 11, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(on ? .primary : .secondary)
                .contentTransition(.interpolate)
            Image(systemName: "bolt.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(on ? Color.accentColor : .secondary)
                .symbolEffect(.bounce, value: reduceMotion ? 0 : pulse)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.6), in: Capsule())
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: on)
    }

    private var glow: some View {
        RadialGradient(
            colors: [Color.accentColor.opacity(app.status.active ? 0.20 : 0.06), .clear],
            center: UnitPoint(x: 0.5, y: 0.32), startRadius: 0, endRadius: 210
        )
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: app.status.active)
    }

    private func durationDigits(_ interval: TimeInterval?) -> some View {
        let total = interval.flatMap { Int(exactly: ($0 / 60).rounded()) } ?? 0
        let hours = total / 60
        let minutes = total % 60
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            if interval == nil {
                bigNumber("–")
            } else {
                if hours > 0 {
                    bigNumber("\(hours)", value: hours)
                    unit("h")
                }
                if minutes > 0 || hours == 0 {
                    bigNumber("\(minutes)", value: minutes)
                        .padding(.leading, hours > 0 ? 6 : 0)
                    unit("min")
                }
            }
        }
        .frame(height: 64)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: total)
    }

    private func clockDigits(_ interval: TimeInterval) -> some View {
        let seconds = max(0, Int(interval.rounded(.up)))
        return Text(timeText(interval))
            .font(.system(size: 56, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
            .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: seconds)
            .frame(height: 64)
    }

    private func bigNumber(_ text: String, value: Int = 0) -> some View {
        Text(text)
            .font(.system(size: 56, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(value)))
    }

    private func unit(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 20, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private func progressBar(_ fraction: Double) -> some View {
        GeometryReader { proxy in
            Capsule()
                .fill(.quaternary)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Color.accentColor.gradient)
                        .frame(width: max(6, proxy.size.width * min(1, max(0, fraction))))
                        .animation(reduceMotion ? nil : .linear(duration: 1), value: fraction)
                }
        }
        .frame(width: 200, height: 6)
    }

    private func timeField(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.callout)
            TextField(label, text: text)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
        }
    }

    private func durationLabel(_ minutes: Int) -> String {
        if minutes.isMultiple(of: 60) {
            return minutes == 60 ? "1 hour" : "\(minutes / 60) hours"
        }
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }

    private func changeSession(_ active: Bool, duration: TimeInterval? = nil) {
        do {
            try app.setAwake(active, duration: duration)
            if active { pulse += 1 }
        } catch {
            app.showError(error)
        }
    }

    private func timeText(_ interval: TimeInterval) -> String {
        guard let seconds = Int(exactly: interval.rounded(.up)) else { return "–" }
        let minutes = seconds / 60 % 60
        let remainder = seconds % 60
        if seconds >= 3600 {
            return "\(seconds / 3600):" + String(format: "%02d:%02d", minutes, remainder)
        }
        return "\(minutes):" + String(format: "%02d", remainder)
    }
}
