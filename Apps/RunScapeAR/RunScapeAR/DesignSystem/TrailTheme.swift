import SwiftUI

/// Shared outdoor palette. Adaptive colors preserve contrast in both appearances.
enum TrailTheme {
    static let canvas = adaptive(light: 0xF5F3EC, dark: 0x17211D)
    static let surface = adaptive(light: 0xFFFEFA, dark: 0x223129)
    static let ink = adaptive(light: 0x243E32, dark: 0xF0F1E7)
    static let secondary = adaptive(light: 0x647166, dark: 0xB3C0B5)
    static let accent = adaptive(light: 0xB84C2B, dark: 0xED9975)
    static let line = adaptive(light: 0xDADFD3, dark: 0x405146)
    static let forest = Color(red: 0.14, green: 0.24, blue: 0.19)
    static let cream = Color(red: 0.96, green: 0.95, blue: 0.91)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

struct TrailButtonStyle: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .foregroundStyle(secondary ? TrailTheme.ink : TrailTheme.canvas)
            .background(secondary ? TrailTheme.surface : TrailTheme.ink, in: RoundedRectangle(cornerRadius: 18))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

struct TrailBrand: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "mountain.2.fill")
                .foregroundStyle(TrailTheme.accent)
            Text("runscape")
                .font(.system(.title3, design: .rounded, weight: .bold))
                .tracking(-0.6)
        }
        .foregroundStyle(TrailTheme.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RunScape AR")
    }
}

struct TrailBadge: View {
    let title: String
    let icon: String

    var body: some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(TrailTheme.ink)
            .background(TrailTheme.surface.opacity(0.9), in: Capsule())
    }
}

struct TrailMetric: View {
    let title: String
    let value: String
    let unit: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(TrailTheme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text(unit).font(.subheadline)
            }
        }
        .foregroundStyle(TrailTheme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TrailSectionHeading: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(TrailTheme.ink)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(TrailTheme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TrailCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: configuration.isPressed)
    }
}
