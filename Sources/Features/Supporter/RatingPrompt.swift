import SwiftUI

/// What the rating bar has been through on this device.
struct RatingPromptState: Equatable {
    /// The App Store's rating sheet was opened, from the bar or from Settings.
    var rated = false
    /// How many times the bar's "×" was tapped.
    var dismissCount = 0
    var lastDismissed: Date?
}

/// When Home offers the "Enjoying Baby Buddy?" bar.
///
/// It hangs off the support-nudge policy because it reads the same counters, and because the two
/// asks have to stay out of each other's way. `DashboardView` shows the bar.
extension SupportNudgeManager {
    /// Days after the first launch before the bar is offered.
    static let ratingAskDays = 7
    /// Records logged on this device before the bar is offered: twice what a tip request waits for.
    static let ratingAskEntries = 20
    /// Days kept clear after a support nudge, so nobody is asked for a tip and a rating in one week.
    static let ratingDaysAfterNudge = 7
    /// Days the bar stays away after its "×".
    static let ratingSnoozeDays = 120
    /// Dismissals after which the bar never returns.
    static let ratingMaxDismissals = 2

    /// The App Store listing with its rating sheet already up, for the row in Settings. The bar
    /// asks with StoreKit's prompt instead, which keeps people in the app.
    static let reviewURL = URL(string: "https://apps.apple.com/app/id6788966667?action=write-review")!

    /// Whether to offer the rating bar.
    ///
    /// Only someone the app is working for is asked: a week in, twenty records logged here, and
    /// `syncIsHealthy`, so a person whose changes aren't reaching their server is left alone.
    func ratingIsDue(now: Date, state: SupportNudgeState, rating: RatingPromptState, syncIsHealthy: Bool) -> Bool {
        guard syncIsHealthy, !rating.rated, rating.dismissCount < Self.ratingMaxDismissals,
              let firstLaunch = state.firstLaunch,
              days(from: firstLaunch, to: now) >= Self.ratingAskDays,
              state.loggedEntries >= Self.ratingAskEntries
        else { return false }
        return isDue(state.lastNudge, after: Self.ratingDaysAfterNudge, now: now)
            && isDue(rating.lastDismissed, after: Self.ratingSnoozeDays, now: now)
    }
}

/// The one-line bar at the top of Home: tap it to rate, or "×" to send it away. It sits in the
/// scroll content and covers nothing.
struct RatingBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var onRate: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 4) {
            Button(action: onRate) { row }
                .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(10) // a tappable target around a deliberately small glyph
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 12)
        .background(BBColor.brandTint, in: RoundedRectangle(cornerRadius: BBRadius.card, style: .continuous))
    }

    /// At accessibility text sizes the question and the button can't share a line, so they stack.
    @ViewBuilder private var row: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                question
                pill.frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        } else {
            HStack(spacing: 12) {
                Circle()
                    .fill(BBColor.card)
                    .frame(width: 30, height: 30)
                    .overlay {
                        Image(systemName: "star.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(BBColor.warning)
                    }
                    .accessibilityHidden(true)
                // The question takes every point the star and the button leave: a spacer here cost it
                // 16, and in a 340-point pane (the open Duo, a small iPhone) that wrapped it.
                question.frame(maxWidth: .infinity, alignment: .leading)
                pill
            }
            .contentShape(Rectangle())
        }
    }

    private var question: some View {
        Text("Enjoying Baby\u{00a0}Buddy?")
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true) // wrap, don't truncate
    }

    private var pill: some View {
        Text("Rate")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(BBColor.primary, in: Capsule())
    }
}
