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
        try await checkActivityChanges(session)
    }

    private static func checkActivityChanges(_ session: URLSession) async throws {
        let state = PollProtocol.state
        state.reset()
        defer { state.reset() }
        let client = GarminClient(transport: session)
        let key = UUID().uuidString
        func fetch(_ activity: PollProtocol.Activity) async throws -> Snapshot {
            state.activity(activity)
            return try await client.fetch(key: key, streets: false, forceNew: false)
        }

        // A corrected Garmin activity can keep its ID, start, distance and duration.
        // Neither an old cached route nor a new file download belongs on a GPS-free run.
        let outdoor = try await fetch(.outdoor)
        precondition(outdoor.hasRoute && outdoor.track?.count == 3 && state.counts.1 == 1)
        for activity in [PollProtocol.Activity.treadmill, .noGPS] {
            let summary = try await fetch(activity)
            precondition(state.counts.1 == 1 && !summary.hasRoute && summary.track == nil)
            precondition(summary.streetMap == nil && summary.routeIdentity == nil && summary.last?.activityId == nil)
            let saved = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(summary))
            precondition(saved.last?.isTreadmill == (activity == .treadmill) && !saved.hasRoute)
            precondition(saved.total == 1 && saved.last?.miles == 1 && saved.last?.pace == "8:00")
            precondition(saved.last?.time == "8:00" && saved.heart == 50)
        }
        let restored = try await fetch(.outdoor)
        precondition(restored.hasRoute && restored.track?.count == 3 && state.counts.1 == 2)
        precondition(state.latestRequests == 0)
        print("PASS outdoor to treadmill to GPS-free run and back, preserving mileage without stale routes or unnecessary downloads")

        let strength = try await client.fetch(key: key, streets: false, forceNew: false, latestActivity: true)
        precondition(state.latestRequests == 1 && state.counts.1 == 2)
        precondition(strength.last?.activityType?.typeKey == "strength_training")
        precondition(strength.last?.time == "25:00" && strength.last?.distance == nil)
        precondition(strength.total == 1 && strength.last?.activityId == nil)
        precondition(!strength.hasRoute && strength.track == nil && strength.streetMap == nil)
        let running = try await fetch(.outdoor)
        precondition(state.latestRequests == 1 && running.hasRoute && running.total == 1)
        print("PASS latest strength session keeps duration and running-only weekly mileage, with all-sports lookup only when selected")
    }
}

private final class PollProtocol: URLProtocol {
    enum Reply { case success, expiredOnce, rejected, limited }
    enum Activity { case outdoor, treadmill, noGPS }
    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var mode = Reply.success
        private var current: Activity?
        private var unfiltered = 0
        private var requests = (0, 0, 0)
        var counts: (Int, Int, Int) { lock.withLock { requests } }
        var latestRequests: Int { lock.withLock { unfiltered } }
        func reset() { lock.withLock { requests = (0, 0, 0); mode = .success; current = nil; unfiltered = 0 } }
        func reply(_ new: Reply) { lock.withLock { mode = new } }
        func activity(_ new: Activity) { lock.withLock { current = new } }
        func next(_ url: URL) -> (Int, Data) {
            lock.withLock {
                let today = Snapshot.dates(.now).last!
                switch url.path {
                case "/personalapitoken-service/personal-api/personal-api-key/token":
                    requests.0 += 1
                    return (200, Data(#"{"access_token":"synthetic"}"#.utf8))
                case "/activitylist-service/activities/search/activities":
                    if let current {
                        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                        if !query.contains(where: { $0.name == "activityType" }) {
                            precondition(query.contains(URLQueryItem(name: "limit", value: "1")))
                            unfiltered += 1
                            let strength = #"[{"startTimeLocal":"\#(today) 00:00:00","duration":1500,"activityId":43,"activityType":{"typeKey":"strength_training"},"hasPolyline":false}]"#
                            return (200, Data(strength.utf8))
                        }
                        precondition(query.contains(URLQueryItem(name: "activityType", value: "running")))
                        let type = current == .treadmill ? "treadmill_running" : "running"
                        let run = #"[{"startTimeLocal":"\#(today) 00:00:00","distance":1609.344,"duration":480,"activityId":42,"activityType":{"typeKey":"\#(type)"},"hasPolyline":\#(current == .outdoor)}]"#
                        return (200, Data(run.utf8))
                    }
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
