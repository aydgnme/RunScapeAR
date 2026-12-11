@testable import CourseCore
import Testing

struct TabletopFitTests {
    @Test func landsFortyCentimetresAcross() {
        let fit = TabletopFit(modelSize: 1)
        #expect(fit.footprint(atScale: fit.initialScale) == 0.4)
        let large = TabletopFit(modelSize: 2)
        #expect(abs(large.footprint(atScale: large.initialScale) - 0.4) < 1e-6)
    }

    @Test func pinchingStaysBetweenTenCentimetresAndOnePointTwoMetres() {
        let fit = TabletopFit()
        #expect(fit.footprint(atScale: fit.clamped(0.001)) == TabletopFit.minimumFootprint)
        #expect(fit.footprint(atScale: fit.clamped(50)) == TabletopFit.maximumFootprint)
        #expect(fit.clamped(0.7) == 0.7)
    }

    @Test func nonsenseScalesFallBackToTheDefault() {
        let fit = TabletopFit()
        #expect(fit.clamped(.nan) == fit.initialScale)
        #expect(fit.clamped(.infinity) == fit.initialScale)
        #expect(TabletopFit(modelSize: 0).initialScale.isFinite)
    }
}
