import Platform
import SwiftUI

/// The course card that stands beside the model in AR. Drawn by SwiftUI into an image, then
/// shown on a plane in the room (TabletopController.setCard). Light colours on purpose: it has to
/// read against any table, in any room light.
struct ARCourseCard: View {
    struct Content: Equatable {
        var name: String
        var stats: String
        var summit: String?
        var live: String?
        var details: [String]
        var expanded: Bool
    }

    let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "mountain.2.fill")
                    .foregroundStyle(Color(red: 0.72, green: 0.30, blue: 0.17))
                Text(content.name)
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .lineLimit(2)
            }
            Text(content.stats)
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
            if let summit = content.summit {
                Text(summit).font(.system(size: 15).monospacedDigit())
            }
            if let live = content.live {
                Label(live, systemImage: "figure.run")
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.14, green: 0.24, blue: 0.19), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
            }
            if content.expanded, !content.details.isEmpty {
                Divider()
                ForEach(content.details, id: \.self) { line in
                    Text(line).font(.system(size: 14).monospacedDigit())
                }
            }
            Text(content.expanded ? "Tap the card for less" : "Tap the card for more")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(red: 0.39, green: 0.44, blue: 0.40))
        }
        .foregroundStyle(Color(red: 0.14, green: 0.24, blue: 0.19))
        .padding(20)
        .frame(width: 380, alignment: .leading)
        .background(Color(red: 1, green: 0.996, blue: 0.98), in: RoundedRectangle(cornerRadius: 22))
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color(red: 0.14, green: 0.24, blue: 0.19).opacity(0.18), lineWidth: 2)
        )
    }

    /// 3× so the text stays sharp when you lean in.
    @MainActor
    static func image(_ content: Content) -> CGImage? {
        let renderer = ImageRenderer(content: ARCourseCard(content: content))
        renderer.scale = 3
        return renderer.cgImage
    }
}

extension ARCourseCard.Content {
    /// The card isn't visible to VoiceOver in the room, so the camera view reads it out.
    var accessibilityText: String {
        ([name, stats, summit, live].compactMap(\.self) + (expanded ? details : [])).joined(separator: ". ")
    }
}

extension CourseSession {
    /// What the AR card says. `live` is the fly-along readout while playing.
    func arCardContent(expanded: Bool, live: String?) -> ARCourseCard.Content {
        var summit: String?
        var details: [String] = []
        if let insights {
            summit = Self.keepTogether(
                "▲ \(CourseFormat.elevation(insights.summit.elevation)) summit · ~"
                    + CourseFormat.duration(insights.timeToSummit)
            ) + "\n" + Self.keepTogether("Finish ~" + CourseFormat.duration(insights.totalTime))
            if let hardest {
                details.append("Hardest: \(hardest.title) · \(hardest.summary)")
            }
            details.append("Lowest point \(CourseFormat.elevation(insights.lowPoint.elevation)) · "
                + "\(CourseFormat.distance(insights.downhillDistance)) downhill")
            if let climb = insights.steepestClimb, let descent = insights.steepestDescent {
                details
                    .append("Steepest: climb \(CourseFormat.percent(climb)) · descent \(CourseFormat.percent(descent))")
            }
            details.append("Estimate: \(settings.pace.model.title), moving time")
        }
        return ARCourseCard.Content(
            name: course.name,
            stats: [
                CourseFormat.distance(course.distance),
                CourseFormat.gain(course.profile?.gain),
                CourseFormat.loss(course.profile?.loss)
            ].joined(separator: " · "),
            summit: summit,
            live: live.map(Self.keepTogether),
            details: details.map(Self.keepTogether),
            expanded: expanded
        )
    }

    /// Lines break only at " · ", never inside "3 h 05 min" or "1,909 m".
    static func keepTogether(_ text: String) -> String {
        text.components(separatedBy: " · ")
            .map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
            .joined(separator: " · ")
    }

    /// Fly-along readout in steps (about 150 per course), so the card redraws a few times a
    /// second at most rather than every frame.
    var arCardLive: String? {
        guard isPlaying, let distance = scrubDistance else { return nil }
        let step = max(100, course.distance / 150)
        return flightReadout(at: (distance / step).rounded(.down) * step)
    }
}
