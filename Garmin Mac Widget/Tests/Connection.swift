import Foundation

// Exercise the same Session.sync path used by the installed Connect button.
// The key, Keychain, transport, widget store and reload request are all local fixtures.
@MainActor
enum ConnectionTests {
    static func run(in root: URL) async throws {
        let folder = root.appending(path: "connection")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(directory: folder)
        try store.save(.fixture())
        let fixture = UUID().uuidString
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ConnectionHTTP.self]
        let http = URLSession(configuration: config)
        defer { http.invalidateAndCancel() }
        let client = GarminClient(transport: http)
        var stored: String?
        var reloads = 0
        let mock = SyncServices(load: {
            guard let stored else { throw Failure.noKey }
            return stored
        }, save: { stored = $0 }, remove: { stored = nil }, fetch: { key, map, force, _ in
            try await client.fetch(key: key, streets: map, forceNew: force)
        }, clear: { await client.clear() }, reload: { reloads += 1 })
        let app = Session(store: store, services: mock)
        let savedAttempt = await app.sync()
        precondition(!savedAttempt && app.message.contains("No key is saved"))
        for (mode, expected) in [(0,"readable token"),(1,"HTTP 400"),(2,"rejected sign-in"),
                                 (3,"run history"),(4,"offline"),(5,"HTTP 503"),(6,"HTTP 403")] {
            ConnectionHTTP.state.set(mode)
            let accepted = await app.sync(key: fixture, enable: true)
            precondition(!accepted && app.message.contains(expected))
            precondition(!app.message.contains(fixture) && !app.message.contains("DO_NOT_DISPLAY"))
            precondition(!app.connected && !app.automatic && stored == nil && reloads == 0)
            precondition(store.read()?.sample == true)
        }

        ConnectionHTTP.state.set(7)
        let accepted = await app.sync(key: fixture, enable: true)
        precondition(accepted && stored == fixture && app.connected && app.automatic && reloads == 1)
        let timeline = Provider(store: store).timeline(now: .now)
        let entry = timeline.entries.first!.snapshot!
        precondition(!entry.sample && entry.total == 100 && entry.last?.pace == "8:00")
        precondition(entry.hrv == 54 && entry.heart == 51 && entry.sleepScore == 93)
        let persisted = try Data(contentsOf: store.file!)
        precondition(!String(decoding: persisted, as: UTF8.self).contains(fixture))
        ConnectionHTTP.state.set(8)
        let refreshed = await app.sync()
        precondition(refreshed && store.read()?.total == 0 && store.read()?.last == nil)
        precondition(reloads == 2)
        await app.disconnect()
        precondition(stored == nil && !app.connected && !app.automatic && reloads == 3)
        try await testCredentialCommit(in: root)
        print("PASS Connect retries, secret-free errors, raw-token sign-in through Session, two-page run total, widget, empty responses and disconnect")
    }

    private static func testCredentialCommit(in root: URL) async throws {
        let folder = root.appending(path: "key-commit")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(directory: folder)
        try store.save(.fixture())
        var previousKey: String?
        var denySave = true
        var writes = 0
        var reloads = 0
        var fresh = Snapshot.build(now: .now, runs: [], daily: nil, sleep: nil, sample: false, hrv: 50)
        let mock = SyncServices(load: { preconditionFailure("New-key setup read Keychain") },
                                save: { key in
                                    writes += 1
                                    if denySave { throw Failure.keychain }
                                    previousKey = key
                                }, remove: { previousKey = nil },
                                fetch: { _, _, _, _ in fresh }, clear: {}, reload: { reloads += 1 })
        let app = Session(store: store, services: mock)
        let original = UUID().uuidString
        let replacement = UUID().uuidString
        let first = await app.sync(key: original, enable: true)
        precondition(!first && !app.connected && !app.automatic && previousKey == nil)
        precondition(store.read()?.sample == true && writes == 1 && reloads == 0)
        denySave = false
        let accepted = await app.sync(key: original, enable: true)
        precondition(accepted && previousKey == original && writes == 2 && reloads == 1)

        // A failed JSON write must not even attempt to replace a working key.
        fresh.hrv = 80
        fresh.last = Run(startTimeLocal: Snapshot.dates(.now).last!, distance: .nan, duration: 60)
        let writeFailed = await app.sync(key: replacement)
        precondition(!writeFailed && app.connected && !app.automatic && app.next == nil)
        precondition(previousKey == original && writes == 2 && reloads == 1)
        precondition(store.read()?.hrv == 50 && app.value?.hrv == 50)

        // A denied Keychain update must restore the previously saved summary.
        fresh.last = nil
        denySave = true
        let denied = await app.sync(key: replacement, enable: true)
        precondition(!denied && !app.automatic && !app.disconnectPending && app.next == nil)
        precondition(previousKey == original && writes == 3 && reloads == 1)
        precondition(store.read()?.hrv == 50 && app.value?.hrv == 50)
        precondition(!app.message.contains(original) && !app.message.contains(replacement))
        denySave = false
        let replaced = await app.sync(key: replacement, enable: false)
        precondition(replaced && previousKey == replacement && store.read()?.hrv == 80 && reloads == 2)
        print("PASS first setup, failed key replacement, write failure and saved summary rollback")
    }
}

private final class ConnectionHTTP: URLProtocol {
    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var mode = 0
        func set(_ n: Int) { lock.withLock { mode = n } }
        func get() -> Int { lock.withLock { mode } }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let mode = Self.state.get()
        let url = request.url!
        let today = Snapshot.dates(.now).last!
        var code = 200
        var body = "DO_NOT_DISPLAY"
        if request.httpMethod == "POST" {
            switch mode {
            case 0: break
            case 1: code = 400
            case 2: code = 401
            case 4:
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            default:
                let end = Int(Date().timeIntervalSince1970)+7200
                let payload = Data(#"{"exp":\#(end)}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
                body = "e30.\(payload).c2FtcGxl\r\n"
            }
        } else if url.path.hasPrefix("/activitylist-service/") {
            switch mode {
            case 3: body = #"[{"startTimeLocal":null}]"#
            case 5: code = 503
            case 6: code = 403
            case 8: code = 204; body = ""
            default:
                let ids = url.query!.contains("start=99") ? 100...100 : 1...99
                body = "[" + ids.map { id in
                    #"{"activityId":\#(id),"distance":1609.344,"duration":480,"startTimeLocal":"\#(today) 00:00:00"}"#
                }.joined(separator: ",") + "]"
            }
        } else if url.path.hasPrefix("/hrv-service/") {
            body = #"{"hrvSummary":{"lastNightAvg":54}}"#
        } else if url.path.hasPrefix("/usersummary-service/") {
            body = #"{"restingHeartRate":51}"#
        } else if url.path.hasPrefix("/sleep-service/") {
            body = #"{"sleepScores":{"overall":{"value":93}}}"#
        } else { code = 204; body = "" }
        let res = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
