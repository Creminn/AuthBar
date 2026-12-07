import Foundation

/// Clicks on the suggestion panel count only once it has stayed where it is for a moment.
/// A page can time a focus change, or move its field, so that the panel turns up under a
/// click that is already on its way; a double-click can land on what the first click opened.
struct ClickGuard {
    static let delay: TimeInterval = 0.5

    private var settledAt: Date

    init(now: Date = Date()) { settledAt = now }

    mutating func moved(now: Date = Date()) { settledAt = now }

    /// Also false if the clock moved backwards.
    func accepts(now: Date = Date()) -> Bool { now.timeIntervalSince(settledAt) >= Self.delay }
}
