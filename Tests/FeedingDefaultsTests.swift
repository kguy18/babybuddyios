import XCTest
import SwiftData
@testable import BabyBuddy

final class FeedingDefaultsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var domain: String!

    override func setUp() {
        domain = "FeedingDefaultsTests.\(UUID())"
        defaults = UserDefaults(suiteName: domain)!
    }
    override func tearDown() { defaults.removePersistentDomain(forName: domain) }

    func testFixedChoicesAreReadAndNotReplacedBySave() {
        defaults.set("fixed", forKey: FeedingDefaults.modeKey)
        defaults.set("formula", forKey: FeedingDefaults.typeKey)
        defaults.set("bottle", forKey: FeedingDefaults.methodKey)
        FeedingDefaults.remember(type: .breastMilk, method: .leftBreast, amount: 120, in: defaults)
        let choices = FeedingDefaults.choices(in: defaults)
        XCTAssertEqual(choices.type, .formula)
        XCTAssertEqual(choices.method, .bottle)
        XCTAssertNil(choices.amount, "My defaults has no amount")
    }

    func testRememberModeUpdatesTypeMethodAndAmount() {
        defaults.set("remember", forKey: FeedingDefaults.modeKey)
        FeedingDefaults.remember(type: .formula, method: .bottle, amount: 120, in: defaults)
        let choices = FeedingDefaults.choices(in: defaults)
        XCTAssertEqual(choices.type, .formula)
        XCTAssertEqual(choices.method, .bottle)
        XCTAssertEqual(choices.amount, 120)
        XCTAssertEqual(Set(defaults.persistentDomain(forName: domain)!.keys),
                       [FeedingDefaults.modeKey, FeedingDefaults.typeKey, FeedingDefaults.methodKey,
                        FeedingDefaults.amountKey])
    }

    func testFeedingSavedWithoutAmountClearsRememberedAmount() {
        defaults.set("remember", forKey: FeedingDefaults.modeKey)
        FeedingDefaults.remember(type: .formula, method: .bottle, amount: 120, in: defaults)
        FeedingDefaults.remember(type: .breastMilk, method: .leftBreast, amount: nil, in: defaults)
        XCTAssertNil(FeedingDefaults.choices(in: defaults).amount)
    }

    @MainActor
    func testLeavingServerClearsPreferences() {
        let keys = [FeedingDefaults.modeKey, FeedingDefaults.typeKey, FeedingDefaults.methodKey,
                    FeedingDefaults.amountKey]
        let previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        let child = SharedDefaults.selectedChildID
        defer {
            for (key, value) in zip(keys, previous) { UserDefaults.standard.set(value, forKey: key) }
            SharedDefaults.selectedChildID = child
        }
        UserDefaults.standard.set("remember", forKey: FeedingDefaults.modeKey)
        FeedingDefaults.remember(type: .formula, method: .bottle, amount: 120)
        let container = LocalStore.makeContainer(inMemory: true)
        LocalStore.wipe(in: container.mainContext)
        for key in keys { XCTAssertNil(UserDefaults.standard.object(forKey: key)) }
    }
}
