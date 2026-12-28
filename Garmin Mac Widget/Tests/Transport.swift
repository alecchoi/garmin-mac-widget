import Foundation

enum TransportTests {
    static func run() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PollProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = GarminClient(transport: session)
        let state = PollProtocol.state
        let first = UUID().uuidString
        let second = UUID().uuidString
        func poll(_ key: String, force: Bool = false) async throws -> Snapshot {
            try await client.fetch(key: key, streets: false, forceNew: force)
        }

        state.reset()
        _ = try await poll(first)
        let repeated = try await poll(first)
        precondition(repeated.track?.count == 3 && repeated.heart == 50)
        precondition(state.counts == (1, 1, 2))
        _ = try await poll(first, force: true)
        _ = try await poll(second)
        precondition(state.counts == (3, 3, 4))
        await client.clear()
        _ = try await poll(second)
        precondition(state.counts == (4, 4, 5))

        state.reply(.expiredOnce)
        _ = try await poll(second)
        precondition(state.counts == (5, 5, 6))
        state.reply(.rejected)
        do { _ = try await poll(second); preconditionFailure("Expected authorization failure") }
        catch Failure.unauthorized {}
        precondition(state.counts == (6, 5, 6))

        state.reply(.limited)
        let start = Date.now
        for _ in 0..<2 {
            do { _ = try await poll(second); preconditionFailure("Expected rate limit") }
            catch Failure.rateLimited(let date) {
                precondition(date.timeIntervalSince(start) >= 3700)
            }
        }
        precondition(state.counts == (7, 5, 6))
        let now = Date(timeIntervalSince1970: 0)
        precondition(GarminClient.retryDate("Thu, 01 Jan 1970 01:00:00 GMT", now: now).timeIntervalSince1970 == 3600)
        precondition(GarminClient.retryDate(nil, now: now).timeIntervalSince1970 == 1800)
        print("PASS simulated refresh, route and token reuse, key replacement, bounded renewal, authorization and rate limits")
    }
}

private final class PollProtocol: URLProtocol {
    enum Reply { case success, expiredOnce, rejected, limited }
    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var mode = Reply.success
        private var requests = (0, 0, 0)
        var counts: (Int, Int, Int) { lock.withLock { requests } }
        func reset() { lock.withLock { requests = (0, 0, 0); mode = .success } }
        func reply(_ new: Reply) { lock.withLock { mode = new } }
        func next(_ url: URL) -> (Int, Data) {
            lock.withLock {
                let today = Snapshot.dates(.now).last!
                switch url.path {
                case "/personalapitoken-service/personal-api/personal-api-key/token":
                    requests.0 += 1
                    return (200, Data(#"{"access_token":"synthetic"}"#.utf8))
                case "/activitylist-service/activities/search/activities":
                    return (200, Data(#"[{"startTimeLocal":"\#(today) 00:00:00","distance":1609.344,"duration":480,"activityId":42}]"#.utf8))
                case "/usersummary-service/usersummary/daily":
                    switch mode {
                    case .expiredOnce: mode = .success; return (401, Data())
                    case .rejected: return (401, Data())
                    case .limited: return (429, Data())
                    case .success:
                        requests.2 += 1
                        return (200, Data(#"{"restingHeartRate":50}"#.utf8))
                    }
                case "/download-service/files/activity/42":
                    requests.1 += 1
                    return (200, FixtureProtocol.archive)
                case "/sleep-service/sleep/dailySleep", "/hrv-service/hrv/" + today,
                     "/hrv-service/hrv/" + Snapshot.previousDay(.now):
                    return (204, Data())
                default: fatalError("Unexpected mock endpoint")
                }
            }
        }
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        precondition(url.host == "personal.connectapi.garmin.com")
        let (status, data) = Self.state.next(url)
        let headers = status == 429 ? ["Retry-After": "3700"] : nil
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
