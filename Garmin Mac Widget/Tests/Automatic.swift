import Foundation

@MainActor
enum AutomaticTests {
    static func run(in dir: URL) async throws {
        let folder = dir.appending(path: "automatic")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(directory: folder)
        let suite = "local.test.Garmin." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        var now = Date()
        var expectedStreets = false
        var fetches = 0
        var reads = 0
        var reloads = 0
        var credential: String?
        var error: Failure?
        func snapshot(_ date: Date) -> Snapshot {
            Snapshot.build(now: date, runs: [], daily: Daily(restingHeartRate: 45, bodyBatteryMostRecentValue: nil),
                           sleep: nil, sample: false, hrv: 61)
        }
        let mock = SyncServices(now: { now }, load: {
            reads += 1
            guard let credential else { throw Failure.keychain }
            return credential
        }, save: { credential = $0 }, remove: { credential = nil },
        fetch: { _, streets, _, _ in
            fetches += 1
            precondition(streets == expectedStreets)
            try await Task.sleep(for: .milliseconds(10))
            if let error { throw error }
            return snapshot(now)
        }, clear: {}, reload: { reloads += 1 })
        let app = Session(store: store, preferences: preferences, services: mock)
        precondition(app.streets)
        try store.save(.fixture())
        await app.checkDue()
        app.setAutomatic(true)
        precondition(reads == 0 && !app.automatic && fetches == 0)

        await app.sync(key: UUID().uuidString, enable: true, map: false)
        precondition(app.automatic && app.connected && app.next == now.addingTimeInterval(1800))
        precondition(fetches == 1 && reloads == 1 && credential != nil)
        await app.checkDue()
        precondition(fetches == 1 && reads == 0)
        now.addTimeInterval(1801)
        let wake = Task { await app.checkDue() }
        await Task.yield()
        await app.checkDue()
        await wake.value
        precondition(fetches == 2 && reads == 1 && reloads == 2)
        let entries = Provider(store: store).timeline(now: now).entries
        precondition(entries.first?.snapshot?.hrv == 61 && entries.first?.snapshot?.heart == 45)
        let saved = store.read()!.updated
        now.addTimeInterval(1801)
        error = .response
        await app.checkDue()
        precondition(store.read()!.updated == saved && reloads == 2)
        now.addTimeInterval(1801)
        await app.checkDue()
        precondition(app.next == now.addingTimeInterval(3600))
        now.addTimeInterval(3601)
        error = .rateLimited(now.addingTimeInterval(7200))
        await app.checkDue()
        let before = fetches
        await app.sync()
        precondition(fetches == before && app.next == now.addingTimeInterval(7200))
        let relaunched = Session(store: store, preferences: preferences, services: mock)
        precondition(!relaunched.streets && relaunched.automatic && relaunched.next == app.next)
        await relaunched.checkDue()
        precondition(fetches == before)
        app.setAutomatic(false)
        now.addTimeInterval(7201)
        await app.checkDue()
        precondition(fetches == before)
        error = .unauthorized
        await relaunched.checkDue()
        precondition(fetches == before + 1 && !relaunched.automatic && relaunched.next == nil)
        precondition(store.read()!.updated == saved)
        error = nil
        await relaunched.sync(enable: true)
        await relaunched.disconnect()
        now.addTimeInterval(7201)
        await relaunched.checkDue()
        precondition(!relaunched.connected && !relaunched.automatic && credential == nil && store.read()?.sample == true)
        precondition(fetches == before + 2)
        expectedStreets = true
        let unwritable = Session(store: Store(directory: nil), preferences: preferences, services: mock)
        await unwritable.sync(key: UUID().uuidString, enable: true)
        precondition(!unwritable.automatic && unwritable.next == nil && !unwritable.connected)
        precondition(credential == nil && !preferences.bool(forKey: "autoEnabled"))

        // A failed removal must leave an explicit retry available, also after relaunch.
        var attempts = 0
        var blocked = mock
        blocked.remove = {
            attempts += 1
            if attempts == 1 { throw Failure.keychain }
            credential = nil
        }
        let partial = Session(store: store, preferences: preferences, services: blocked)
        let started = await partial.sync(key: UUID().uuidString, enable: true)
        precondition(started && partial.automatic)
        let beforeRemoval = (reads, fetches)
        await partial.disconnect()
        precondition(partial.disconnectPending && !partial.automatic && !partial.connected)
        precondition(credential != nil && partial.next == nil && store.read()?.sample == true)
        let retry = Session(store: store, preferences: preferences, services: blocked)
        precondition(retry.disconnectPending && retry.message.contains("Retry disconnect"))
        now.addTimeInterval(3600)
        await retry.checkDue()
        let blockedRefresh = await retry.sync()
        precondition(!blockedRefresh)
        precondition(attempts == 1 && reads == beforeRemoval.0 && fetches == beforeRemoval.1)
        await retry.disconnect()
        precondition(attempts == 2 && credential == nil && !retry.disconnectPending)
        precondition(!retry.connected && !retry.automatic && store.read()?.sample == true)
        precondition(!preferences.bool(forKey: "disconnectPending"))
        print("PASS failed key deletion, safe relaunch and explicit disconnect retry without reads")

        // Exercise the real sleep task with a saved summary just short of its next due time.
        // The disconnect case above removed the synthetic key. This is a separate connected session.
        credential = UUID().uuidString
        try store.save(snapshot(Date().addingTimeInterval(-1799.5)))
        preferences.set(true, forKey: "autoEnabled")
        var clock = mock
        clock.now = { Date() }
        let timed = Session(store: store, preferences: preferences, services: clock)
        let initial = fetches
        await timed.checkDue()
        precondition(fetches == initial)
        for _ in 0..<80 {
            if fetches > initial && !timed.busy { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(fetches == initial + 1 && timed.next! > Date().addingTimeInterval(1700))
        timed.setAutomatic(false)
        precondition(timed.next == nil && !preferences.bool(forKey: "autoEnabled"))
        print("PASS timer firing, wake coalescing, launch, offline backoff, rate limits, denied key, storage failure, pause and disconnect")
        var choices: [Bool] = []
        var offline = false
        let sportService = SyncServices(load: { UUID().uuidString }, fetch: { _, _, _, allSports in
            choices.append(allSports)
            if offline { throw Failure.response }
            var result = snapshot(.now)
            result.latestActivity = allSports
            return result
        }, clear: {}, reload: {})
        let first = Session(store: store, services: sportService)
        precondition(!first.latestActivity)
        await first.sync(allSports: true)
        let again = Session(store: store, services: sportService)
        precondition(again.latestActivity)
        await again.sync()
        offline = true
        await again.sync(allSports: false)
        precondition(again.latestActivity && store.read()?.latestActivity == true)
        offline = false
        await again.sync(allSports: false)
        precondition(!again.latestActivity && choices == [true, true, false, false])
        print("PASS activity source persists on relaunch, refreshes and failed switches")
    }
}
