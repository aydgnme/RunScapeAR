import Foundation
import Platform

/// Fly-along playback (like Strava's 3D flyover): the camera follows the route, the profile
/// marker and readout move with it. With a climb selected, only that climb plays.
extension CourseSession {
    static let speeds: [Double] = [1, 2, 4]

    /// Where the flight plays: the AR model while the table view is open, else the 3D view.
    var flyer: any CourseFlying {
        flightTarget ?? controller
    }

    /// What the play button plays: the selected section, or the whole course.
    var playRange: ClosedRange<Double> {
        selection.map { $0.startDistance ... $0.endDistance } ?? 0 ... course.distance
    }

    var playTitle: String {
        selection.map { "Fly \($0.title)" } ?? "Fly the course"
    }

    /// Seconds at 1×: long enough to read the terrain, short enough to watch to the end.
    var baseFlightDuration: TimeInterval {
        let kilometres = (playRange.upperBound - playRange.lowerBound) / 1000
        return selection == nil ? min(max(kilometres * 2.4, 20), 90) : min(max(kilometres * 8, 8), 30)
    }

    func play(reduceMotion: Bool) {
        guard !isPlaying, let scene = controller.currentScene, let line = controller.currentLine else { return }
        let range = playRange
        if flyPath.map({ $0.startDistance != range.lowerBound || $0.endDistance != range.upperBound }) ?? true {
            flyPath = FlyPath(scene: scene, line: line, from: range.lowerBound, to: range.upperBound)
            playFraction = 0
        }
        guard let path = flyPath else { return }
        // A scrubbed position inside the range is where playback picks up.
        if let scrub = scrubDistance, range.contains(scrub), scrub < range.upperBound - 1 {
            playFraction = (scrub - range.lowerBound) / (range.upperBound - range.lowerBound)
        }
        if playFraction >= 0.999 {
            playFraction = 0
        }
        cancelScrubFade()
        flyer.fly(path, from: playFraction, duration: baseFlightDuration / playSpeed, follow: !reduceMotion)
        isPlaying = true
        followReduceMotion = reduceMotion
        playTask?.cancel()
        playTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, isPlaying, let fraction = flyer.flightFraction else { return }
                playFraction = fraction
                scrubDistance = path.distance(at: fraction)
                if fraction >= 1 {
                    finishFlight()
                    return
                }
            }
        }
    }

    func pause() {
        guard isPlaying else { return }
        playTask?.cancel()
        if let reached = flyer.stopFlying() {
            playFraction = reached
        }
        isPlaying = false
    }

    func togglePlay(reduceMotion: Bool) {
        if isPlaying {
            pause()
        } else {
            play(reduceMotion: reduceMotion)
        }
    }

    /// 1× → 2× → 4× → 1×; a running flight continues from where it is at the new speed.
    func cycleSpeed() {
        let next = Self.speeds.firstIndex(of: playSpeed).map { Self.speeds[($0 + 1) % Self.speeds.count] } ?? 1
        let wasPlaying = isPlaying
        pause()
        playSpeed = next
        if wasPlaying {
            play(reduceMotion: followReduceMotion)
        }
    }

    /// The route moved (terrain arrived) or the range changed: rebuild the path, keep the place.
    func invalidateFlight() {
        // The AR model is a copy taken when the table view opened: its route doesn't move.
        guard flightTarget == nil else { return }
        let wasPlaying = isPlaying
        pause()
        flyPath = nil
        if wasPlaying {
            play(reduceMotion: followReduceMotion)
        }
    }

    func stopFlight() {
        pause()
        flyPath = nil
        playFraction = 0
    }

    private func finishFlight() {
        flyer.stopFlying()
        isPlaying = false
        playFraction = 1
        endScrub()
    }

    /// HUD line while flying: "km 12.4 · 2,140 m · 8.0% · ~1 h 12 min".
    func flightReadout(at distance: Double) -> String {
        var parts = [readout(at: distance).components(separatedBy: " · ").prefix(3).joined(separator: " · ")]
        if let profile = course.profile {
            let time = TimeEstimator(settings: settings.pace).time(on: profile, from: 0, to: distance)
            parts.append("~\(CourseFormat.duration(time))")
        }
        return parts.joined(separator: " · ")
    }
}
