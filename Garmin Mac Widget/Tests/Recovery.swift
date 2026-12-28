import Foundation

enum RecoveryTests {
    private static func checkMileageRollover() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let sunday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 23, minute: 59))!
        let monday = calendar.date(byAdding: .minute, value: 1, to: sunday)!
        precondition(Snapshot.dates(sunday) == (21...27).map { "2026-12-\($0)" })
        precondition(Snapshot.previousDay(monday) == "2026-12-27")
        precondition(Snapshot.dates(monday) == ["2026-12-28"])
        let runs = [("2026-12-21", 8), ("2026-12-22", 2), ("2026-12-27", 4)].map { day, miles in
            Run(startTimeLocal: day + " 08:00:00", distance: Double(miles) * 1609.344, duration: 600)
        }
        let before = Snapshot.build(now: sunday, runs: runs, daily: nil, sleep: nil, sample: false)
        precondition(before.total == 14 && before.weeklyTotal(at: sunday) == 14)
        precondition(before.weekEnd == monday && before.weeklyTotal(at: monday) == nil)
        let after = Snapshot.build(now: monday, runs: runs, daily: nil, sleep: nil, sample: false)
        precondition(after.week == [0] && after.total == 0 && after.last?.miles == 4)
        let mondayRun = Run(startTimeLocal: "2026-12-28 00:00:00", distance: 1609.344, duration: 480)
        let updated = Snapshot.build(now: monday, runs: runs + [mondayRun], daily: nil, sleep: nil, sample: false)
        precondition(updated.total == 1 && updated.week == [1])
    }

    static func run() async throws {
        checkMileageRollover()
        // A synthetic request ID isolates URLProtocol observations between sessions.
        func fetch(_ scenario: RecoveryHTTP.Type, repeatWithCache: Bool = false) async throws -> Snapshot {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [scenario]
            let transport = URLSession(configuration: config)
            let id = UUID().uuidString
            defer {
                transport.invalidateAndCancel()
                let requests = RecoveryHTTP.trace.finish(id)
                precondition(requests.sorted() == scenario.previous.keys.sorted(), "Unexpected previous-day request count or field")
            }
            let client = GarminClient(transport: transport)
            let result = try await client.fetch(key: id, streets: false, forceNew: true)
            precondition(!result.sample && result.total == 1 && result.last?.pace == "8:00")
            if repeatWithCache {
                let next = try await client.fetch(key: id, streets: false, forceNew: false)
                precondition(next.heart == result.heart && next.hrv == result.hrv && next.sleepScore == result.sleepScore)
                let previous = Snapshot.previousDay(next.updated)
                precondition(next.heartDay == (result.heartDay == nil ? nil : previous))
                precondition(next.hrvDay == (result.hrvDay == nil ? nil : previous))
                precondition(next.sleepScoreDay == (result.sleepScoreDay == nil ? nil : previous))
            }
            return result
        }

        let valid = try await fetch(RecoveryHTTP.self)
        precondition(valid.heart == 51 && valid.hrv == 54 && valid.sleepScore == 93)
        precondition(valid.heartDay == nil && valid.hrvDay == nil && valid.sleepScoreDay == nil)
        precondition((valid.recoveryIssues ?? []).isEmpty)

        for scenario in [Missing.self, Unusable.self] as [RecoveryHTTP.Type] {
            let empty = try await fetch(scenario)
            precondition(empty.heart == nil && empty.hrv == nil && empty.sleepScore == nil)
            precondition(empty.heartDay == nil && empty.hrvDay == nil && empty.sleepScoreDay == nil)
            precondition((empty.recoveryIssues ?? []).isEmpty)
        }

        let prior = try await fetch(Yesterday.self, repeatWithCache: true)
        let yesterday = Snapshot.previousDay(prior.updated)
        precondition(prior.heart == 51 && prior.hrv == 54 && prior.sleepScore == 93)
        precondition(prior.heartDay == yesterday && prior.hrvDay == yesterday && prior.sleepScoreDay == yesterday)
        precondition((prior.recoveryIssues ?? []).isEmpty)
        let persisted = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(prior))
        precondition(persisted.heartDay == yesterday && persisted.hrvDay == yesterday && persisted.sleepScoreDay == yesterday)
        precondition(persisted.week == prior.week)

        let mixed = try await fetch(MixedDays.self, repeatWithCache: true)
        precondition(mixed.heart == 51 && mixed.hrv == 67 && mixed.sleepScore == 93)
        precondition(mixed.heartDay == nil && mixed.sleepScoreDay == nil)
        precondition(mixed.hrvDay == Snapshot.previousDay(mixed.updated))
        precondition((mixed.recoveryIssues ?? []).isEmpty)

        let partial = try await fetch(Malformed.self)
        precondition(partial.heart == nil && partial.hrv == 54 && partial.sleepScore == nil)
        let issues = partial.recoveryIssues ?? []
        precondition(issues.count == 2)
        precondition(issues.contains(RecoveryIssue(reading: "Resting HR", reason: "Unreadable response")))
        precondition(issues.contains(RecoveryIssue(reading: "Sleep score", reason: "Unreadable response")))

        let failed = try await fetch(EndpointFailures.self)
        precondition(failed.heart == nil && failed.hrv == nil && failed.sleepScore == nil)
        let errors = failed.recoveryIssues ?? []
        precondition(errors.count == 3)
        precondition(errors.contains(RecoveryIssue(reading: "Resting HR", reason: "Permission denied")))
        precondition(errors.contains(RecoveryIssue(reading: "HRV", reason: "HTTP 404")))
        precondition(errors.contains(RecoveryIssue(reading: "Sleep score", reason: "HTTP 500")))
        let encoded = try JSONEncoder().encode(failed)
        precondition(!String(decoding: encoded, as: UTF8.self).contains("DO_NOT_DISPLAY"))
        let restored = try JSONDecoder().decode(Snapshot.self, from: encoded)
        precondition(restored.recoveryIssues == failed.recoveryIssues)

        let network = try await fetch(OfflineHRV.self)
        precondition(network.heart == 51 && network.sleepScore == 93 && network.hrv == nil)
        precondition(network.recoveryIssues == [RecoveryIssue(reading: "HRV", reason: "Network error")])

        do {
            _ = try await fetch(Throttled.self)
            preconditionFailure("Recovery rate limit was ignored")
        } catch Failure.rateLimited { }
        do {
            _ = try await fetch(Unauthorized.self)
            preconditionFailure("Recovery authorization failure was ignored")
        } catch Failure.unauthorized { }

        print("PASS recovery readings, absent and unusable data, partial errors, privacy, authorization and throttling")
        print("PASS local Monday mileage rollover, Sunday run retained, dated recovery and selective previous-day requests")
    }
}

private final class RecoveryTrace: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [String: (days: [String], requests: [String])] = [:]

    func begin(_ id: String, days: [String]) {
        lock.withLock {
            if sessions[id]?.days != days { sessions[id] = (days, []) }
        }
    }

    func isPrevious(_ id: String, _ field: String, _ day: String) -> Bool {
        lock.withLock {
            guard let period = sessions[id]?.days else { preconditionFailure("Missing activity request") }
            if day == period.last! { return false }
            precondition(day == period.first!, "Recovery lookups must stop at yesterday")
            sessions[id]!.requests.append(field)
            return true
        }
    }

    func finish(_ id: String) -> [String] {
        lock.withLock { sessions.removeValue(forKey: id)?.requests ?? [] }
    }
}

private class RecoveryHTTP: URLProtocol {
    typealias Reply = (Int, String)
    static let trace = RecoveryTrace()
    class var previous: [String: Reply] { [:] }
    class var heart: Reply { (200, #"{"restingHeartRate":51}"#) }
    class var hrv: Reply { (200, #"{"hrvSummary":{"lastNightAvg":54}}"#) }
    class var sleep: Reply { (200, #"{"sleepScores":{"overall":{"value":93}}}"#) }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        precondition(url.host == "personal.connectapi.garmin.com")
        // Echo the local fixture ID in the unused signature segment of the mock token.
        let id = String(request.value(forHTTPHeaderField: "Authorization")!.split { $0 == "." || $0 == " " }.last!)
        precondition(UUID(uuidString: id) != nil)
        func queryDay(_ key: String) -> String {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            return items.first { $0.name == key }!.value!
        }
        func reading(_ field: String, _ day: String, _ today: Reply) -> Reply {
            guard Self.trace.isPrevious(id, field, day) else { return today }
            guard let prior = Self.previous[field] else { preconditionFailure("Unexpected previous-day fallback") }
            return prior
        }
        let reply: Reply
        switch url.path {
        case "/personalapitoken-service/personal-api/personal-api-key/token":
            let expires = Int(Date.now.timeIntervalSince1970) + 7200
            let payload = Data(#"{"exp":\#(expires)}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
            reply = (200, "e30.\(payload).\(id)")
        case "/activitylist-service/activities/search/activities":
            let day = queryDay("endDate")
            let local = DateFormatter()
            local.locale = Locale(identifier: "en_US_POSIX")
            local.timeZone = .current
            local.dateFormat = "yyyy-MM-dd"
            let now = local.date(from: day)!
            let days = Snapshot.dates(now)
            precondition(days.last == day && queryDay("startDate") == days.first!)
            precondition(Calendar.current.component(.weekday, from: local.date(from: days.first!)!) == 2)
            Self.trace.begin(id, days: [Snapshot.previousDay(now), day])
            reply = (200, #"[{"activityId":42,"startTimeLocal":"\#(day) 00:00:00","distance":1609.344,"duration":480}]"#)
        case "/download-service/files/activity/42": reply = (204, "")
        case "/usersummary-service/usersummary/daily": reply = reading("heart", queryDay("calendarDate"), Self.heart)
        case "/sleep-service/sleep/dailySleep": reply = reading("sleep", queryDay("date"), Self.sleep)
        case let path where path.hasPrefix("/hrv-service/hrv/"): reply = reading("hrv", url.lastPathComponent, Self.hrv)
        default: preconditionFailure("Unexpected recovery fixture request")
        }
        let (status, body) = reply
        if status == 0 {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private class Missing: RecoveryHTTP {
    override class var previous: [String: Reply] { ["heart": heart, "hrv": hrv, "sleep": sleep] }
    override class var heart: Reply { (204, "") }
    override class var hrv: Reply { (200, "null") }
    override class var sleep: Reply { (200, "{}") }
}

private final class Yesterday: Missing {
    override class var previous: [String: Reply] {
        ["heart": RecoveryHTTP.heart, "hrv": RecoveryHTTP.hrv, "sleep": RecoveryHTTP.sleep]
    }
}

private final class MixedDays: RecoveryHTTP {
    override class var hrv: Reply { (204, "") }
    override class var previous: [String: Reply] { ["hrv": (200, #"{"hrvSummary":{"lastNightAvg":67}}"#)] }
}

private final class Unusable: RecoveryHTTP {
    override class var previous: [String: Reply] { ["heart": heart, "hrv": hrv, "sleep": sleep] }
    override class var heart: Reply { (200, #"{"restingHeartRate":0}"#) }
    override class var hrv: Reply { (200, #"{"hrvSummary":{"lastNightAvg":-1}}"#) }
    override class var sleep: Reply { (200, #"{"sleepScores":{"overall":{"value":90,"qualifierKey":"INVALID"}}}"#) }
}

private final class Malformed: RecoveryHTTP {
    override class var heart: Reply { (200, "DO_NOT_DISPLAY") }
    override class var sleep: Reply { (200, #"{"sleepScores":{"overall":{"value":"oops"}}}"#) }
}

private final class EndpointFailures: RecoveryHTTP {
    override class var heart: Reply { (403, "DO_NOT_DISPLAY") }
    override class var hrv: Reply { (404, "DO_NOT_DISPLAY") }
    override class var sleep: Reply { (500, "DO_NOT_DISPLAY") }
}

private final class OfflineHRV: RecoveryHTTP {
    override class var hrv: Reply { (0, "") }
}
private final class Throttled: RecoveryHTTP {
    override class var sleep: Reply { (429, "") }
}
private final class Unauthorized: RecoveryHTTP {
    override class var hrv: Reply { (401, "") }
}
