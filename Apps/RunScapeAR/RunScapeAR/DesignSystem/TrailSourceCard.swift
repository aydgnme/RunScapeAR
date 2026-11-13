import SwiftUI

struct TrailSourceCard<Actions: View>: View {
    let icon: String
    let title: String
    let status: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(title, systemImage: icon)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(TrailTheme.ink)
            Text(status)
                .font(.subheadline)
                .foregroundStyle(TrailTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            actions
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TrailTheme.surface, in: RoundedRectangle(cornerRadius: 24))
    }
}
