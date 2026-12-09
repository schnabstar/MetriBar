import MetriBarKit
import SwiftUI

/// A thin rounded bar for a fraction from 0 to 1.
struct UsageBar: View {
    let fraction: Double
    var color: Color = .accentColor
    var height: CGFloat = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(color.gradient)
                    .frame(width: geometry.size.width * clamped)
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .default, value: clamped)
        .accessibilityHidden(true)
    }

    private var clamped: Double {
        min(max(fraction.isFinite ? fraction : 0, 0), 1)
    }
}

/// A ring with the value in the center, colored by its Glances level.
struct RingGauge: View {
    let title: String
    /// 0 … 100
    let percent: Double?
    let level: Level
    /// Text in the center, usually the percentage.
    let value: String
    var detail: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Grows with Dynamic Type on iPhone and iPad, so the value keeps fitting.
    @ScaledMetric(relativeTo: .title2) private var diameter: CGFloat = 104
    @ScaledMetric(relativeTo: .title2) private var lineWidth: CGFloat = 10

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(.quaternary, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(level.color.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .default, value: fraction)
                Text(value)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .numericTransition(percent)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 14)
            }
            .frame(width: diameter, height: diameter)
            Text(title)
                .font(.headline)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, detail].compactMap { $0 }.joined(separator: ", "))
    }

    private var fraction: Double {
        guard let percent, percent.isFinite else { return 0 }
        return min(max(percent / 100, 0), 1)
    }
}

extension View {
    /// Rolls changing digits like Apple's apps do, unless Reduce Motion is on.
    func numericTransition(_ value: Double?) -> some View {
        modifier(NumericTransition(value: value.flatMap { $0.isFinite ? $0 : nil } ?? 0))
    }
}

private struct NumericTransition: ViewModifier {
    let value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(.numericText(value: value))
            .animation(reduceMotion ? nil : .default, value: value)
    }
}
