import Foundation
import Testing
@testable import Domain

@Suite("Validation chain")
struct PipelineTests {
    let grid = TriangleGrid.standard

    @Test("Fixes worse than 50 m, or without accuracy, are dropped (FR-09)")
    func accuracy() {
        let pipeline = LocationPipeline.standard(grid: grid)
        #expect(pipeline.process(sample(chisinauCentre, accuracy: 65)) == .rejected(.inaccurate(meters: 65)))
        #expect(pipeline.process(sample(chisinauCentre, accuracy: -1)) == .rejected(.inaccurate(meters: -1)))
        guard case .accepted = pipeline.process(sample(chisinauCentre, accuracy: 50)) else {
            Issue.record("A 50 m fix should pass")
            return
        }
    }

    @Test("Fixes faster than 25 km/h are dropped, using reported speed (FR-10)")
    func reportedSpeed() {
        let pipeline = LocationPipeline.standard(grid: grid)
        guard case .rejected(.tooFast(let kmh)) = pipeline.process(sample(chisinauCentre, speed: 10)) else {
            Issue.record("10 m/s should be rejected")
            return
        }
        #expect(abs(kmh - 36) < 0.001)
        guard case .accepted = pipeline.process(sample(chisinauCentre, speed: 1.4)) else {
            Issue.record("Walking speed should pass")
            return
        }
    }

    @Test("Without reported speed, speed is measured from the previous accepted fix")
    func measuredSpeed() {
        let pipeline = LocationPipeline.standard(grid: grid)
        _ = pipeline.process(sample(chisinauCentre, at: 0))
        // 500 m in 30 s = 60 km/h: a car.
        let far = chisinauCentre.offset(meters: 500, bearing: 90)
        guard case .rejected(.tooFast) = pipeline.process(sample(far, at: 30)) else {
            Issue.record("Car speed should be rejected")
            return
        }
        // 100 m in 60 s = 6 km/h from the last accepted fix: walking.
        let near = chisinauCentre.offset(meters: 100, bearing: 0)
        guard case .accepted = pipeline.process(sample(near, at: 60)) else {
            Issue.record("Walking speed should pass")
            return
        }
    }

    @Test("A second fix in the same tile within 30 s is a duplicate (FR-11)")
    func duplicates() {
        let pipeline = LocationPipeline.standard(grid: grid)
        let centre = grid.centroidCoordinate(of: grid.tile(containing: chisinauCentre))
        _ = pipeline.process(sample(centre, at: 0))
        #expect(pipeline.process(sample(centre, at: 10)) == .rejected(.duplicate))
        guard case .accepted = pipeline.process(sample(centre, at: 41)) else {
            Issue.record("After 30 s the same tile should pass again")
            return
        }
    }

    @Test("An accepted fix reveals a ring of tiles (FR-15)")
    func ring() {
        let pipeline = LocationPipeline.standard(grid: grid)
        guard case .accepted(let tiles) = pipeline.process(sample(chisinauCentre)) else {
            Issue.record("Expected acceptance")
            return
        }
        #expect(tiles == grid.tiles(within: 25, of: chisinauCentre))
    }

    @Test("Consecutive fixes fill the gap between them (FR-14), but not across a long jump")
    func gapFilling() {
        let pipeline = LocationPipeline.standard(grid: grid)
        let start = chisinauCentre
        let next = start.offset(meters: 150, bearing: 45)
        _ = pipeline.process(sample(start, at: 0))
        guard case .accepted(let filled) = pipeline.process(sample(next, at: 100)) else {
            Issue.record("Expected acceptance")
            return
        }
        #expect(filled.contains(grid.tile(containing: start.offset(meters: 75, bearing: 45))))

        let jump = next.offset(meters: 400, bearing: 45)
        guard case .accepted(let isolated) = pipeline.process(sample(jump, at: 400)) else {
            Issue.record("Expected acceptance")
            return
        }
        #expect(isolated == grid.tiles(within: 25, of: jump))
    }

    @Test("reset() forgets the previous fix, so no gap is filled after a pause")
    func resetContinuity() {
        let pipeline = LocationPipeline.standard(grid: grid)
        _ = pipeline.process(sample(chisinauCentre, at: 0))
        pipeline.reset()
        let next = chisinauCentre.offset(meters: 100, bearing: 90)
        guard case .accepted(let tiles) = pipeline.process(sample(next, at: 60)) else {
            Issue.record("Expected acceptance")
            return
        }
        #expect(tiles == grid.tiles(within: 25, of: next))
    }

    @Test("A new rule is one new handler inserted into the chain (NFR-16)")
    func extensibility() {
        final class NightHandler: LocationHandler {
            override func handle(_ sample: LocationSample) -> PipelineOutcome {
                sample.timestamp == referenceDate ? .rejected(.duplicate) : forward(sample)
            }
        }
        let pipeline = LocationPipeline([NightHandler(), AccuracyHandler(), TileResolver(grid: grid)])
        #expect(pipeline.process(sample(chisinauCentre, at: 0)) == .rejected(.duplicate))
        guard case .accepted = pipeline.process(sample(chisinauCentre, at: 1)) else {
            Issue.record("Expected acceptance")
            return
        }
    }
}
