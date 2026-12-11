import SwiftUI

/// Decorative contour lines, deliberately independent of the user's route data.
struct TrailContours: View {
    var color = TrailTheme.ink

    var body: some View {
        Canvas { context, size in
            for ring in 0 ..< 18 {
                var path = Path()
                let radius = CGFloat(24 + ring * 13)
                for step in 0 ... 160 {
                    let angle = Double(step) / 160 * .pi * 2
                    let ripple = 1 + 0.11 * sin(angle * 3) + 0.07 * cos(angle * 5 + Double(ring) * 0.14)
                    let point = CGPoint(
                        x: size.width * 0.64 + cos(angle) * radius * ripple * 1.25,
                        y: size.height * 0.49 + sin(angle) * radius * ripple * 0.78
                    )
                    if step == 0 {
                        path.move(to: point)
                    } else {
                        path.addLine(to: point)
                    }
                }
                path.closeSubpath()
                context.stroke(path, with: .color(color.opacity(ring.isMultiple(of: 4) ? 0.22 : 0.1)), lineWidth: 1)
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct TrailStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .light))
                .frame(width: 76, height: 76)
                .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 24))
            Text(title)
                .font(.system(.title2, design: .serif, weight: .semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(TrailTheme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(TrailButtonStyle())
                    .padding(.top, 6)
            }
        }
        .foregroundStyle(TrailTheme.ink)
        .padding(28)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TrailLoadingView: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ProgressView(title)
                .font(.subheadline)
                .tint(TrailTheme.accent)
            ForEach(0 ..< 3) { _ in
                VStack(alignment: .leading, spacing: 16) {
                    RoundedRectangle(cornerRadius: 5).frame(width: 90, height: 10)
                    RoundedRectangle(cornerRadius: 7).frame(maxWidth: 240).frame(height: 24)
                    RoundedRectangle(cornerRadius: 5).frame(width: 160, height: 14)
                }
                .foregroundStyle(TrailTheme.line.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 24))
                .accessibilityHidden(true)
            }
        }
        .foregroundStyle(TrailTheme.secondary)
        .padding(24)
    }
}
