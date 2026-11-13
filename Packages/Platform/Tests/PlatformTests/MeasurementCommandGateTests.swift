@testable import Platform
import Testing

@Test
func recreatedCameraDoesNotReplayPastButtonPresses() {
    var gate = MeasurementCommandGate(resetID: 2, markID: 3, placeID: 1, undoID: 1)
    #expect(gate.consume(reset: 2, mark: 3, place: 1, undo: 1) == nil)
    #expect(gate.consume(reset: 2, mark: 4, place: 1, undo: 1) == .mark)
    #expect(gate.consume(reset: 2, mark: 4, place: 1, undo: 1) == nil)
}

@Test
func resetDiscardsPendingMarkInsteadOfAddingFirstPointAgain() {
    var gate = MeasurementCommandGate(resetID: 0, markID: 0, placeID: 0, undoID: 0)
    #expect(gate.consume(reset: 1, mark: 1, place: 0, undo: 0) == .reset)
    #expect(gate.consume(reset: 1, mark: 1, place: 0, undo: 0) == nil)
    #expect(gate.consume(reset: 1, mark: 2, place: 0, undo: 0) == .mark)
}

@Test
func undoDiscardsMarkFromTheSameUpdate() {
    var gate = MeasurementCommandGate(resetID: 0, markID: 2, placeID: 0, undoID: 0)
    #expect(gate.consume(reset: 0, mark: 3, place: 0, undo: 1) == .undo)
    #expect(gate.consume(reset: 0, mark: 3, place: 0, undo: 1) == nil)
}

@Test
func scanningWithoutNewButtonRequestsNeverCreatesACommand() {
    var gate = MeasurementCommandGate(resetID: 0, markID: 0, placeID: 0, undoID: 0)
    for _ in 0 ..< 100 {
        #expect(gate.consume(reset: 0, mark: 0, place: 0, undo: 0) == nil)
    }
    #expect(gate.consume(reset: 0, mark: 0, place: 1, undo: 0) == .place)
    #expect(gate.consume(reset: 0, mark: 0, place: 1, undo: 0) == nil)
}
