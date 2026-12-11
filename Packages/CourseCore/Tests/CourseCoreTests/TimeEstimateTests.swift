@testable import CourseCore
import Foundation
import Testing

struct TimeEstimateTests {
    /// 1 km flat (51 × 20 m) then 1 km at 10 % (+100 m).
    private func flatThenClimb() throws -> ElevationProfile {
        let flat = Array(repeating: 1000.0, count: 50)
        let climb = (0 ... 50).map { 1000 + Double($0) * 2 }
        return try #require(Fixture.profile(flat + climb))
    }

    @Test func effortKilometresCountHundredMetresOfClimbAsOneKilometre() throws {
        let profile = try flatThenClimb()
        let effort = TimeEstimator.effortKilometres(on: profile, from: 0, to: profile.length)
        #expect(abs(effort - 3) < 0.05, "2 km + 100 m / 100 = 3 effort-km, got \(effort)")
    }

    @Test func effortModelMultipliesByFlatPace() throws {
        let profile = try flatThenClimb()
        let estimator = TimeEstimator(settings: PaceSettings(model: .effortKilometres, flatPace: 300))
        #expect(abs(estimator.time(on: profile) - 900) < 15)
        #expect(abs(estimator.time(on: profile, from: 0, to: 1000) - 300) < 6, "flat km at flat pace")
    }

    @Test func toblerKeepsTheFlatPaceAndSlowsOnSlopes() {
        #expect(abs(TimeEstimator.toblerSlowdown(slope: 0) - 1) < 1e-9)
        #expect(abs(TimeEstimator.toblerSlowdown(slope: 0.1) - 1.419) < 0.01, "e^(3.5·0.15 − 3.5·0.05)")
        #expect(TimeEstimator.toblerSlowdown(slope: -0.05) < 1, "gentle downhill is fastest")
        #expect(TimeEstimator.toblerSlowdown(slope: -0.3) > 1, "steep downhill slows you down")
        #expect(TimeEstimator.toblerSlowdown(slope: .nan) == 1)
    }

    @Test func learnedPaceUsesThePacePerEffortKilometre() {
        let runs = [
            PastRun(distance: 10000, ascent: 200, duration: 3600),
            PastRun(distance: 8000, ascent: 0, duration: 2400),
            PastRun(distance: 5000, ascent: 100, duration: 1800)
        ]
        // 23 km + 3 effort-km = 26 effort-km in 7800 s = 300 s per effort-km.
        #expect(TimeEstimator.learnedPace(from: runs) == 300)
        #expect(TimeEstimator.learnedPace(from: Array(runs.prefix(2))) == nil, "needs three runs")
        #expect(
            TimeEstimator.learnedPace(from: runs + [PastRun(distance: 500, ascent: 0, duration: 9999)]) == 300,
            "short runs are ignored"
        )
    }

    @Test func learnedModelFallsBackToFlatPaceUntilLearned() throws {
        let profile = try flatThenClimb()
        let unlearned = TimeEstimator(settings: PaceSettings(model: .learned, flatPace: 300))
        let effort = TimeEstimator(settings: PaceSettings(model: .effortKilometres, flatPace: 300))
        #expect(unlearned.time(on: profile) == effort.time(on: profile))
    }
}

struct CourseInsightsTests {
    private func outAndBack() async throws -> Course {
        let up = (0 ... 60).map { 1000 + Double($0) * 2 }
        let flat = Array(repeating: 1120.0, count: 10)
        let elevations: [Double?] = Fixture.flat(1000, count: 10) + up + flat + up.reversed()
        return try await CourseAnalyzer().analyze(Fixture.imported(elevations: elevations))
    }

    @Test func summitLowPointAndTimes() async throws {
        let course = try await outAndBack()
        let insights = try #require(CourseInsights(course: course, settings: PaceSettings(flatPace: 360)))
        #expect(abs(insights.summit.elevation - 1120) < 5)
        #expect(insights.summit.distance > 1000 && insights.summit.distance < course.distance * 0.75)
        #expect(insights.timeToSummit > 0 && insights.timeToSummit < insights.totalTime)
        #expect(abs(insights.gain - insights.loss) < 10)
        #expect(insights.downhillDistance > 1000)
        #expect((insights.steepestClimb ?? 0) > 8)
    }

    @Test func noProfileNoInsights() async throws {
        let bare = try await CourseAnalyzer().analyze(Fixture.imported(elevations: Array(repeating: nil, count: 30)))
        #expect(CourseInsights(course: bare, settings: PaceSettings()) == nil)
        #expect(ElevationCallout.callouts(for: bare).isEmpty)
    }

    @Test func calloutsPutTheSummitFirstAndKeepTheirDistance() async throws {
        let course = try await outAndBack()
        let callouts = ElevationCallout.callouts(for: course)
        #expect(callouts.first?.kind == .summit)
        for (index, callout) in callouts.enumerated() {
            for other in callouts[(index + 1)...] {
                #expect(abs(callout.distance - other.distance) >= 400)
            }
        }
    }
}
