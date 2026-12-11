/// Consumes UI request counters once per camera lifetime. A recreated camera
/// starts at the current counters, so historical button presses are not replayed.
public struct MeasurementCommandGate: Sendable {
    public enum Command: Equatable, Sendable {
        case reset, mark, place, undo
    }

    private var resetID: Int
    private var markID: Int
    private var placeID: Int
    private var undoID: Int

    public init(resetID: Int, markID: Int, placeID: Int, undoID: Int) {
        self.resetID = resetID
        self.markID = markID
        self.placeID = placeID
        self.undoID = undoID
    }

    public mutating func consume(reset: Int, mark: Int, place: Int, undo: Int) -> Command? {
        let shouldReset = reset != resetID
        let shouldMark = mark != markID
        let shouldPlace = place != placeID
        let shouldUndo = undo != undoID
        resetID = reset
        markID = mark
        placeID = place
        undoID = undo
        // Reset/undo invalidate point requests from the same UI update.
        if shouldReset {
            return .reset
        }
        if shouldUndo {
            return .undo
        }
        if shouldPlace {
            return .place
        }
        if shouldMark {
            return .mark
        }
        return nil
    }
}
