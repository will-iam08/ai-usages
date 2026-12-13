import Foundation

/// What this Mac is doing, as far as spending a network round trip goes.
struct RefreshConditions: Equatable, Sendable {
    var lowPowerMode = false
    var thermalState: ProcessInfo.ThermalState = .nominal
    var displayAsleep = false

    /// Quiet enough to refresh: not in Low Power Mode, the display on, and
    /// not running hot. `.fair` is warm, not hot, so it still counts as open.
    var isOpen: Bool {
        !lowPowerMode && !displayAsleep &&
            thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }
}

enum RefreshTrigger: Sendable {
    /// The app just started.
    case launch
    /// The person's refresh interval came round.
    case scheduled
    /// The person asked for a refresh.
    case manual
    /// The Mac or its display woke.
    case wake
    /// Low Power Mode ended, or the Mac cooled down.
    case conditionsCleared
}

struct RefreshPolicy: Sendable {
    /// Wakes and cleared conditions refresh only when the last refresh is at
    /// least this old, so a lid that opens twice does not read twice.
    static let wakeDebounce: TimeInterval = 60

    func shouldRefresh(
        _ trigger: RefreshTrigger,
        conditions: RefreshConditions,
        sinceLastRefresh: TimeInterval?
    ) -> Bool {
        switch trigger {
        case .launch, .manual:
            return true
        case .scheduled:
            return conditions.isOpen
        case .wake, .conditionsCleared:
            guard conditions.isOpen else { return false }
            guard let sinceLastRefresh else { return true }
            return sinceLastRefresh >= Self.wakeDebounce
        }
    }

    /// The trigger a change in conditions amounts to, if any. A wake wins
    /// over the gate opening: it waits for the network to come back, which a
    /// "conditions cleared" refresh at the same moment would not.
    static func trigger(
        from old: RefreshConditions,
        to new: RefreshConditions,
        isWake: Bool
    ) -> RefreshTrigger? {
        if isWake { return .wake }
        if !old.isOpen && new.isOpen { return .conditionsCleared }
        return nil
    }
}

/// Where the scheduled refresh asks whether this is a good moment, and how
/// wakes and cleared conditions reach the store.
@MainActor
protocol RefreshGate: AnyObject {
    var conditions: RefreshConditions { get }
    var onTrigger: (@MainActor (RefreshTrigger) -> Void)? { get set }
}

/// A gate that is always open and never fires. The store's default, so
/// nothing reads this Mac's power state unless the app asks it to.
@MainActor
final class OpenRefreshGate: RefreshGate {
    var conditions: RefreshConditions { RefreshConditions() }
    var onTrigger: (@MainActor (RefreshTrigger) -> Void)?
}
