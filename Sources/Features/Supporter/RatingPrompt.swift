import Foundation

/// When the app may ask for an App Store rating.
///
/// The ask is StoreKit's own prompt, so this only picks the moment to request it. It hangs off the
/// support-nudge policy because it reads the same counters, and because the two asks have to stay
/// out of each other's way. `DashboardView` does the asking, a few seconds after a record is logged.
extension SupportNudgeManager {
    /// Days after the first launch before the first ask.
    static let ratingAskDays = 7
    /// Records logged on this device before the first ask: twice what a tip request waits for.
    static let ratingAskEntries = 20
    /// Days kept clear after a support nudge, so nobody is asked for a tip and a rating in one week.
    static let ratingDaysAfterNudge = 7
    /// Days between asks. StoreKit shows its prompt three times a year at most.
    static let ratingRepeatDays = 120

    /// Whether to request the rating prompt now.
    ///
    /// Only someone the app is working for is asked: a week in, twenty records logged here, and
    /// `syncIsHealthy`, so a person whose changes aren't reaching their server is left alone.
    func ratingIsDue(now: Date, state: SupportNudgeState, lastAsked: Date?, syncIsHealthy: Bool) -> Bool {
        guard syncIsHealthy,
              let firstLaunch = state.firstLaunch,
              days(from: firstLaunch, to: now) >= Self.ratingAskDays,
              state.loggedEntries >= Self.ratingAskEntries
        else { return false }
        return isDue(state.lastNudge, after: Self.ratingDaysAfterNudge, now: now)
            && isDue(lastAsked, after: Self.ratingRepeatDays, now: now)
    }
}
