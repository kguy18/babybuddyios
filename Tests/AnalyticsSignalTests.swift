import XCTest
@testable import BabyBuddy

#if DEBUG
/// Captures what the typed ``Analytics`` helpers emit, via the DEBUG-only recorder seam.
///
/// Signals are fire-and-forget and normally no-ops in a test host (no App ID is configured), so
/// without this the whole vocabulary is unverifiable — and its correctness is not cosmetic: a
/// parameter that silently stops being attached, or carries the wrong value, produces a dashboard
/// that reads fine and means something else.
final class SignalRecorder {
    private(set) var signals: [(name: String, parameters: [String: String])] = []

    init() {
        Analytics.recorder = { [weak self] name, parameters in
            self?.signals.append((name, parameters))
        }
    }

    /// Detach the seam. Always `defer` this — a leaked recorder would capture another test's signals.
    func stop() { Analytics.recorder = nil }

    var names: [String] { signals.map(\.name) }

    /// The parameters of the one signal with this name, or `nil` if it wasn't emitted.
    func parameters(_ name: String) -> [String: String]? {
        signals.first { $0.name == name }?.parameters
    }
}

/// Pins the signal names and parameter dictionaries of the analytics vocabulary.
///
/// The privacy promise is enforced here as much as the funnel is: `PRIVACY.md` enumerates exactly
/// what leaves the device, so a parameter set that quietly grows is a documentation defect as well
/// as a behavioural one. Every assertion below is on the *whole* dictionary rather than on
/// individual keys, so an added parameter fails rather than passes unnoticed.
final class AnalyticsSignalTests: XCTestCase {
    private var recorder: SignalRecorder!

    override func setUp() {
        super.setUp()
        Analytics.resetLaunchDedupe() // the once-per-launch dedupe outlives any one test
        recorder = SignalRecorder()
    }

    override func tearDown() {
        recorder.stop()
        recorder = nil
        super.tearDown()
    }

    // MARK: - Errors

    /// The server's message never leaves the device, only the keys it named — the values are
    /// whatever the user typed.
    func testServerRejectedNeverCarriesTheServersMessage() {
        Analytics.report(.badRequest(status: 400, message: "notes: 'Ollie fed at Grandma's'",
                                     fields: ["notes"]))
        let parameters = recorder.parameters("Error.serverRejected") ?? [:]
        XCTAssertEqual(parameters, ["reason": "badRequest-400", "fields": "notes"])
        XCTAssertFalse(parameters.values.contains { $0.contains("Ollie") })
    }

    /// The privacy guarantee of `shape`: it is reported only when it round-trips through the closed
    /// vocabulary. Every other decode failure carries a `DecodingError` description, which can
    /// quote the value it choked on — so an unrecognized detail must be dropped, not sent.
    func testDecodingNeverCarriesAFreeTextDetailAsAShape() {
        Analytics.report(.decoding("No value associated with key notes (\"Ollie fed at Grandma's\")"))
        let parameters = recorder.parameters("Error.serverRejected") ?? [:]
        XCTAssertEqual(parameters, ["reason": "decoding"])
        XCTAssertFalse(parameters.values.contains { $0.contains("Ollie") })
    }

    // MARK: - Sick mode

    /// Undo on "Sick mode ended" restores the same start, and counts as an undo, not a new start.
    @MainActor
    func testUndoingAnEndIsNotAStart() throws {
        let store = SickModeStore(defaults: UserDefaults(suiteName: "AnalyticsSickMode-\(UUID())")!)
        let container = LocalStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let startedAt = Date.now.addingTimeInterval(-3600)
        store.turnOn(1, at: startedAt, source: .settings)
        store.turnOff(1, source: .home, in: context)
        UndoToastCenter.shared.undo(in: context)
        XCTAssertEqual(store[1].startedAt, startedAt)
        XCTAssertEqual(recorder.names, ["SickMode.started", "SickMode.ended", "SickMode.endUndone"])
        XCTAssertEqual(recorder.parameters("SickMode.started"), ["source": "settings"])
        XCTAssertEqual(recorder.parameters("SickMode.ended"), ["source": "home"])
    }
}
#endif
