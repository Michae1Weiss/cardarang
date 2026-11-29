// Environment switches for screenshots without tapping, as in the Linux app's debug.rs; Debug
// builds only. In the simulator: `SIMCTL_CHILD_CARDARANG_OPEN=study xcrun simctl launch …`.

import Foundation

enum Debug {
    #if DEBUG
    private static let environment = ProcessInfo.processInfo.environment
    #else
    private static let environment: [String: String] = [:]
    #endif

    /// `CARDARANG_OPEN=study` starts in a session.
    static let openStudy = environment["CARDARANG_OPEN"] == "study"
    /// `CARDARANG_REVEAL=1` uncovers the first card.
    static let reveal = environment["CARDARANG_REVEAL"] == "1"
    /// `CARDARANG_DRAG=<points>` holds the first card dragged that far, negative to the left.
    static let drag = environment["CARDARANG_DRAG"].flatMap(Double.init) ?? 0
}
