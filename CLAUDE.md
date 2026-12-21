@AGENTS.md

# BabyBuddy

An offline-first iOS client for a self-hosted [Baby Buddy](https://github.com/babybuddy/babybuddy) server. SwiftUI + SwiftData, a widget/App Intents extension, no backend of its own.

## Versioning and releases

- **Never bump `MARKETING_VERSION` unprompted.** It is the App Store version, and a new one sends the next TestFlight build through App Store review instead of straight to testers. It changes only when the owner asks for a release — ask first, every time.
- **Build numbers aren't committed.** The Release workflow (`.github/workflows/release.yml`, run by
  hand from `main`) archives `main` with one more than App Store Connect's highest build of the
  version and passes it to `xcodebuild`.
  `CURRENT_PROJECT_VERSION` in `project.yml` only numbers local builds, so there is nothing to bump.
  Each upload pushes a `build/<version>/<build>` tag on the commit it built, and that tag is the only
  record of which commit a build came from.
- `MARKETING_VERSION` lives in `project.yml` and applies to the app and the widget alike; App Store
  Connect rejects an upload whose extension version doesn't match the app's.
- Apple stops taking builds for a version once it's approved, so TestFlight builds need a release
  in progress: a `MARKETING_VERSION` on `main` that is newer than the live one.
- **Prepare Release** (`.github/workflows/prepare-release.yml`, run by hand from `main` after the
  release-preparation PR merges) sends the version's `appstore` notes to App Store Connect's
  What's New, in English for every language the listing has, attaches a build and the App Review sign-in QR (`APP_REVIEW_QR_PNG_BASE64` in the
  1Password Environment), and drafts a GitHub Release. It submits the version for review
  only when run with `submit`. It never builds, changes a version number or tags; rerun it
  whenever the notes change.
- **The listing** (name, subtitle, description, keywords, URLs, promotional text) is in the
  private `listingDir` from `appstore.json`, one folder per language. `scripts/asc listing
  <version> [--dry-run]` sends the fields that differ and adds any language that has a folder,
  with What's New from the notes. `/kguydev:appstore` runs it after Prepare Release.
  `scripts/asc listing-pull <version>` writes App Store Connect's listing into the folder, never
  over a file that is already there.
- **Publish Release** (`.github/workflows/publish-release.yml`, run by hand from `main`) publishes
  a version's draft GitHub Release on the commit of the build Apple shipped (its build tag),
  creating the `v<version>` tag there, rebuilds babybuddy.app, posts the notes to the feedback
  site's changelog, sets the requests on the milestone to Shipped (AGENTS.md, "Feedback
  requests"), and closes the milestone. It runs only once App Store
  Connect reports the version `READY_FOR_DISTRIBUTION`. GitHub Releases carry notes and an App
  Store link, never a build. `scripts/asc status <version>` asks App Store Connect the same
  question locally.

## Merging

The owner never merges; the agent merges only on their say-so. The one merge signal is the owner
writing "merge it" or "merge" in chat. "looks good", "nice" and anything else are not approval. On
that signal, confirm the PR checks are green, then run `gh pr merge <n> --squash --delete-branch`.

## Sorting PRs: a milestone or `internal`

Every PR gets exactly one of the two, so the public history says what each change was for and the
release notes can be written from the milestone:

- **A user would notice it** — a feature, a fix, a wording change, an accessibility fix: put it on
  the milestone titled with the App Store version it will ship in (`1.1.0`, no `v`).
- **Nobody using the app would notice** — CI, tests, tooling, docs, refactors: add the `internal`
  label, no milestone, and leave `## What to test` empty.
- **A test or CI PR that also fixes something in `Sources/` or `Widgets/` is user-visible.** The
  tests find real bugs — #120, #121, #123 and #124 each carried one under a title about tests. Go
  by the diff, not the title; better still, split the fix out.

## Build

- The project is generated: **run `xcodegen generate` after adding or removing a Swift file.** `BabyBuddy.xcodeproj` is gitignored.
- The repo lives under `~/Documents`, which iCloud manages — it stamps `com.apple.FinderInfo` on the built `.appex` and codesigning then fails with "resource fork… detritus not allowed". **Build to a `-derivedDataPath` outside `~/Documents`.**
- `Sources/Shared` and `Sources/Persistence` compile into the widget target too — keep app-only dependencies out of them.

## CI

- `.github/workflows/pr.yml` builds and tests every PR that touches code, on **GitHub's
  runners**, which are free because this repository is public: `macos-26` for
  `build-and-test`, `ubuntu-latest` for the docs-only filter and the attribution check.
  Pinned to `macos-26`, not `macos-latest` — the suite needs iOS 26+, and `-latest` moves to
  the next major on GitHub's schedule.
- The self-hosted runners (`scripts/runner.sh` on the Mac, `scripts/runner-linux.sh` on the
  Linux box) are no longer used by this workflow. They were free too, but a job only ran when
  that machine was awake, reachable and not already busy, and a wedged runner connection or a
  simulator another process had upset both read as CI failures.
- CI runs `xcodegen generate` then `xcodebuild ... test CODE_SIGNING_ALLOWED=NO` against the
  newest available iPhone simulator. The scheme builds the widget as a dependency, so an
  app-only import added to `Sources/Shared` or `Sources/Persistence` fails there.
- Beside the unit tests, the UI tests (`scripts/ui-test.sh`, below) with one retry per test, in
  three `ui` shards of whole classes, balanced by measured time, under a 40-minute cap. A failed shard uploads
  `UITests.xcresult`, with a screenshot of each failure.
- The `server` lane runs one PR at a time: its job sits in a `demo-server` concurrency group with
  `queue: max`, because every run signs into the same demo server.
- Both run unsigned on purpose: without the App Group the store and the keychain fall back to
  app-only locations, which is all the app itself needs. Only Home Screen widgets need signing.
- Docs-only PRs (`*.md`, `Docs/`) skip the macOS job. Any other path builds.
- The `duo` jobs run the UI tests on an iPhone Duo simulator (iOS 27.1) on GitHub's preview
  `xcode-27` image, and `duo (build)` prints the Xcode and Swift versions it used.
  `duo (build)` builds the UI tests once and three shards of whole classes run that build
  (`UI_TEST_XCTESTRUN` in `scripts/ui-test.sh`), each under a 40-minute cap. They aren't required
  and `build-and-test` doesn't wait for them, because a preview image can queue for a long time;
  they start once `build-and-test` is done, so they never hold a runner a required lane needs. A
  new UI test class goes in a shard of both `ui` and `duo`; the `changes` job fails until it does.
- The three Duo UI shards run only on a PR that touches `Sources/`, `Widgets/`, `UITests/`,
  `scripts/ui-test.sh` or `pr.yml` (the `changes` job's `duo-ui` output). Any other code PR, such
  as a version bump or a tooling change, still gets `duo (build)` and `duo (open)`.
- macOS jobs share one pool of five runners across both images, so a Duo job that started early
  would hold a slot a required lane is waiting for. That is why the Duo jobs wait.
- `release-notes` runs on every PR, docs-only ones included: `node scripts/asc.mjs validate`
  checks that each version in `Docs/release-notes.md` has a non-empty `appstore` block, that the
  newest has a `whatsnew` block, and that the store text fits App Store Connect's 4,000 characters. It reports through
  `build-and-test`, the one check the ruleset requires. `node --test scripts/*.test.mjs`
  runs the tests for `quackback.mjs`, which need nothing installed.

## What earns a test

A test stays only if a red result would point at a bug a user could hit. In December 2026 the
suite was cut from 885 tests to 384 because most failures were noise; keep it that way.

- **Write a unit test** for logic that can lose, duplicate or corrupt records (sync, the queue,
  conflicts, migration), for what the server sends and what we send back, for real computation
  (time zones, durations, charts, forecasts, reminders), and for credentials, headers and purchases.
- **Unit-test what a widget tile does when tapped**, even when it is a small mapping: Home Screen
  widgets can't be UI-tested, so a unit test is the only automated check they get.
- **Write a UI test** only for a flow someone has to get through: sign in, log, edit, delete with a
  working Cancel, start and stop a timer, resolve a conflict, search, sign out. One test per flow.
- **Don't write a test** for where something sits or whether it fits (frames, the fold, the
  largest text size), for exact wording or a translation, for a constant or a mapping restated
  from the source, for what the compiler or Apple's frameworks already guarantee, for a stub or a
  debug hook, or for anything that has to wait on a real clock. Check those by eye, and give the
  PR the `no-ui-test` label with the reason.

## UI tests

- **A change to a flow adds or updates a UI test** in `UITests/`, or its PR says why not
  (a widget, a purchase, the camera, layout or wording only). Home Screen widgets aren't UI-tested — driving
  SpringBoard is too brittle — so their logic lives in unit tests.
- Run them with `scripts/ui-test.sh`, the same command CI runs. Locally it leases a fresh slim
  simulator from simlock (AGENTS.md, "Simulators"); on CI, or without simlock, it uses its own
  named simulator ("BabyBuddy UI Tests"), erased first. Extra `xcodebuild` arguments pass through, e.g.
  `-only-testing:BabyBuddyUITests/DialogTests`. They have their own scheme, `BabyBuddyUITests`, so
  `xcodebuild test` on `BabyBuddy` stays unit-only.
- Tests subclass `UITestCase` and `launch()` a clean install: `BB_UITEST=1` wipes the store, both
  defaults domains, the keychain and pending notifications before anything reads them, and
  `BB_DEMO=1` seeds. Pass other `BB_*` hooks to `launch`.
- `scripts/ui-test.sh --server` is the second lane: `UITests/Server` signs into the demo Baby Buddy
  server (the one App Review uses) and checks pushes, pulls, conflicts and rejections against its
  API. CI passes the repo secrets `BB_E2E_SERVER_URL` and `BB_E2E_TOKEN`; locally they come from the
  login keychain (`security add-generic-password -a "$USER" -s babybuddy-e2e-url -w`, and
  `…-s babybuddy-e2e-token -w`). Without them the tests skip, so the default lane needs nothing but
  the simulator. Those tests only ever touch records carrying their own marker, and delete them
  afterwards; that bundle is never uploaded, because the sign-in types the token.
- Query by what VoiceOver reads; add an `accessibilityIdentifier` only for a label that repeats.
  Demo data is relative to launch time: compare before and after, never a clock time or a "Today"
  total. Reach editors through "+" ▸ More… — the quick-add rows are due to log in one tap (#78).
- Tap tabs with `tab("Home")` and go back with `back(from: "<title>")`, never through
  `app.tabBars` or a navigation bar's buttons: on iPhone Duo the tabs and the main screen's bar
  buttons sit in a trailing rail (`UITestCase.hasRail`). Sheets keep their own navigation bar there.
  A test that leaves the app calls `skipIfAppCantBeLeft()` first: the Duo simulator ignores the
  Home button.
- XCUITest can't unfold a Duo. `scripts/ui-test.sh --duo-open` unfolds one with duoctl
  (`scripts/duoctl`, pinned to one upstream commit), fails unless the inner screen took over, and
  runs `SmokeTests` there, as CI's `duo (open)` job does. Where things sit either side of the
  fold is checked by eye (`BB_FOLD=1` lays the open display out on any simulator); the split
  itself is unit-tested in `FoldLayoutTests`. duoctl drives private simulator interfaces: it is a
  stopgap until Apple ships a supported way to fold the simulator, and a new Xcode can break it.
  The Duo simulator is heavy on this Mac, so run one test locally
  (`scripts/ui-test.sh --duo-open -only-testing:BabyBuddyUITests/SmokeTests/testTabsRenderDemoData`)
  and leave the lane to CI.
- `UITests/Screenshots` holds the App Store screenshots. The global `/store-screenshots` skill runs
  them through ascelerate and the `BabyBuddyScreenshots` scheme; no CI lane or `scripts/ui-test.sh`
  run does. This repo is public, so their config, copy and final images stay out of it.
- The keyboard covers the tab bar, so a tab tap with it up lands on a key: type `\n` first. An
  active search also hides the Timeline toolbar until its "Close" button ends it.
- Notifications and Live Activities live outside the app, in SpringBoard: `UITestCase` has
  `springboard`, `pressHome()` and `openNotificationCenter()` for them. A Live Activity is
  `springboard.otherElements["activity-content-view"]`; a delivered alert is matched by its text,
  on its banner or its Notification Center row. `BB_TIMER_ALERT_SECONDS` and
  `BB_DOSE_ALERT_SECONDS` shorten the waits — 30 minutes and 4 hours otherwise.

## UI

- Design tokens live in `Sources/Shared/DesignSystem.swift` (`BBColor`, `BBFont`, `BBRadius`); shared components in `Sources/Features/Shared/DesignComponents.swift`. Use them rather than system styling — every screen is on the design system.
- **Don't use `confirmationDialog`.** On iOS 26 SwiftUI anchors it to its source button as a popover, and UIKit drops the cancel action in popover presentation — a destructive dialog then ships with no way back. Use `.alert`, or a design-system view (`SignOutDialog`, `StopTimerSheet`).
- **Don't put `.invalidatableContent()` in a widget.** Inside a tile's `Button(intent:)` the Home Screen stops treating it as a button, so a tap opens the app and logs nothing (#319). The `unit` job fails on it.
- Verify UI on an **iOS 26 simulator**. The default booted one here is often iOS 18.6, where dialogs and the tab bar behave differently.
- **Put `.accessibilityElement(children: .contain)` before an `.accessibilityLabel` on a container.** On a plain stack or card the label is stamped onto every child: the sign-out dialog read both its buttons, and the Trends period picker all three segments, as that one label.

## Running it

`BB_DEMO=1` runs against seeded local data with no network. `BB_START_TAB=settings|timeline|trends` opens a tab directly; other hooks are documented at their call sites.

```bash
SIMCTL_CHILD_BB_DEMO=1 SIMCTL_CHILD_BB_START_TAB=settings xcrun simctl launch booted com.kurtisguy.BabyBuddy
```
