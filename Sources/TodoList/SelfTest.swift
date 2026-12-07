import AppKit

/// Checks run with `TodoList --self-test` (XCTest isn't available without Xcode).
@MainActor
func runSelfTest() -> Bool {
    let run = SelfTestRun()
    let realSettings = ["panelFrame", "dockAttachment"].map { UserDefaults.standard.object(forKey: $0) as? String }
    testDayDate(run)
    testStore(run)
    testAttachments(run)
    testTileLayout(run)
    testTileRename(run)
    testTileEditMenu(run)
    testTileEditShowsWholeText(run)
    testWindowGrowsWhileEditingTile(run)
    testClickOutsideEndsEdit(run)
    testAppearanceColors(run)
    testTileShowsWholeDescription(run)
    testEntryFieldGrows(run)
    testStatusMenu(run)
    testWindowMenu(run)
    testPlacementNearIcon(run)
    testDockGeometry(run)
    testDockController(run)
    testDockRejectsBadFrames(run)
    testSecurity(run)
    testChipShowsRealIcon(run)
    testReviewFixes(run)
    testDayChangeOnMainThread(run)
    testSleep(run)
    testSleepButton(run)
    testRepeatRule(run)
    testSeriesStore(run)
    testRepeatButton(run)
    testRepeatReviewFixes(run)
    testDailyOnChosenDays(run)
    testCatchUpIncludesUpcoming(run)
    let after = ["panelFrame", "dockAttachment"].map { UserDefaults.standard.object(forKey: $0) as? String }
    run.expect(after == realSettings, "the self-test left the app's saved window settings alone, got \(after) vs \(realSettings)")
    print(run.failures == 0 ? "All self-tests passed" : "\(run.failures) self-test failure(s)")
    return run.failures == 0
}

/// Counts and prints failed checks.
final class SelfTestRun {
    private(set) var failures = 0

    func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
        guard !condition else { return }
        failures += 1
        print("FAIL \(message())")
    }

    /// A fresh empty folder for one test case.
    func tempDir() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TodoListTest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// A throwaway settings store, so tests never touch the app's real saved window spot.
func selfTestDefaults() -> UserDefaults {
    let suite = "TodoListSelfTest-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}
