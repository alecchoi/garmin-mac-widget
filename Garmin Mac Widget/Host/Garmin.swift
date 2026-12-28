import Foundation
import Security
import CryptoKit

enum RequestStage: String {
    case login = "Sign-in"
    case activities = "Activity history"
    case daily = "Daily summary"
    case sleep = "Sleep"
    case hrv = "HRV"
    case download = "Activity route"

    init(_ path: String) {
        switch path {
        case let p where p.hasPrefix("/personalapitoken-service/"): self = .login
        case let p where p.hasPrefix("/activitylist-service/"): self = .activities
        case let p where p.hasPrefix("/sleep-service/"): self = .sleep
        case let p where p.hasPrefix("/hrv-service/"): self = .hrv
        case let p where p.hasPrefix("/download-service/"): self = .download
        default: self = .daily
        }
    }

    var accept: String {
        switch self {
        case .login: return "*/*"
        case .download: return "application/zip, application/x-zip-compressed, application/octet-stream"
        default: return "application/json"
        }
    }
}

enum Failure: Error {
    case keychain, noKey, response, incomplete, unauthorized, rateLimited(Date)
    case invalidKey, tokenFormat, expiredToken, activityFormat, http(RequestStage, Int)
    case network(RequestStage, URLError.Code)
    case permission(RequestStage)

    // Use fixed text and numeric status codes only. Never display a server body or request.
    var explanation: String {
        switch self {
        case .invalidKey: return "Paste the Personal API key alone, without spaces or extra lines."
        case .noKey: return "No key is saved on this Mac. Enter your Personal API key to connect."
        case .keychain: return "macOS Keychain couldn’t read or save the key. Check Keychain access and try again."
        case .tokenFormat: return "Garmin replied, but its sign-in response didn’t contain a readable token."
        case .expiredToken: return "Garmin returned an expired token. Check the clock on this Mac and retry."
        case .unauthorized: return "Garmin rejected sign-in. Check that your Personal API key is current and complete."
        case .permission(let stage): return "Garmin denied access to \(stage.rawValue) (HTTP 403). Check your Garmin permissions."
        case .http(_, 504): return "Garmin’s server timed out (HTTP 504). Try refreshing again shortly."
        case .http(_, let status) where (500...599).contains(status):
            return "Garmin’s service is temporarily unavailable (HTTP \(status)). Try again shortly."
        case .http(let stage, let status): return "\(stage.rawValue) failed. Garmin returned HTTP \(status)."
        case .activityFormat: return "Garmin replied, but the run history was incomplete or unreadable."
        case .incomplete: return "Garmin returned too many activities to verify the weekly total."
        case .network(let stage, let code):
            switch code {
            case .notConnectedToInternet: return "This Mac is offline. Reconnect and retry."
            case .timedOut: return "\(stage.rawValue) timed out. Try again in a moment."
            case .cannotFindHost, .dnsLookupFailed: return "This Mac couldn’t resolve Garmin’s server address. Check your network."
            case .secureConnectionFailed, .serverCertificateUntrusted: return "This Mac couldn’t establish a secure connection to Garmin."
            default: return "\(stage.rawValue) network error (\(code.rawValue)). Check your connection and retry."
            }
        case .rateLimited: return "Garmin has requested a pause."
        case .response: return "Unexpected Garmin response. Please retry."
        }
    }
}

enum Vault {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "local.GarminMacWidget") + ".personal",
         kSecAttrAccount as String: "personal-api",
         kSecAttrSynchronizable as String: false]
    }
    static func load() throws -> String {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { throw Failure.noKey }
        guard status == errSecSuccess,
              let data = item as? Data, let key = String(data: data, encoding: .utf8) else { throw Failure.keychain }
        return key
    }
    static func save(_ key: String) throws {
        let attrs: [String: Any] = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(query.merging(attrs) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
        } else if status != errSecSuccess { throw Failure.keychain }
    }
    static func remove() throws {
        let result = SecItemDelete(query as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw Failure.keychain }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Garmin {
    static func fetch(_ key: String, streets: Bool, transport: URLSession? = nil) async throws -> Snapshot {
        try await GarminClient(transport: transport).fetch(key: key, streets: streets, forceNew: true)
    }
}

actor GarminClient {
    private struct Token: Decodable {
        let access_token: String?
        let accessToken: String?
        let token: String?
        let expires_in: TimeInterval?
    }

    // Garmin's Personal API returns a bare JWT. The exp claim is only a cache
    // deadline hint. Garmin validates the bearer on every authenticated request.
    private static func parseToken(_ data: Data, now: Date = .now) throws -> (token: String, until: Date) {
        guard data.count <= 65536, let text = String(data: data, encoding: .utf8) else {
            throw Failure.tokenFormat
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let wrapped = try? JSONDecoder().decode(Token.self, from: data)
        let raw = wrapped?.access_token ?? wrapped?.accessToken ?? wrapped?.token ?? trimmed
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~+/=")
        guard !token.isEmpty, token.unicodeScalars.allSatisfy(allowed.contains) else { throw Failure.tokenFormat }
        var lifetime = min(86400, wrapped?.expires_in ?? 86400)
        if wrapped == nil || token.contains(".") {
            let parts = token.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3, !parts.contains(where: { $0.isEmpty }) else { throw Failure.tokenFormat }
            var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            payload += String(repeating: "=", count: (4 - payload.utf8.count % 4) % 4)
            struct Claims: Decodable { let exp: Double }
            guard let bytes = Data(base64Encoded: payload),
                  let claims = try? JSONDecoder().decode(Claims.self, from: bytes) else { throw Failure.tokenFormat }
            lifetime = min(lifetime, claims.exp - now.timeIntervalSince1970)
        }
        guard lifetime > 0 else { throw Failure.expiredToken }
        return (token, now.addingTimeInterval(max(0, lifetime - min(3600, lifetime / 10))))
    }

    private struct RouteCache {
        let id: Int64
        let track: [TrackPoint]
        let map: Data?
    }

    private let transport: URLSession?
    private var fingerprint: SHA256.Digest?
    private var access: (token: String, until: Date)?
    private var route: RouteCache?
    private struct PriorReadings {
        let day: String
        var heart: Int?
        var hrv: Int?
        var score: Int?
    }
    private var priorReadings: PriorReadings?
    private var retryAfter: Date?
    private var active: UUID?

    init(transport: URLSession? = nil) {
        self.transport = transport
    }

    func clear() {
        priorReadings = nil
        active = nil
        fingerprint = nil
        access = nil
        route = nil
        retryAfter = nil
    }

    func fetch(key: String, streets: Bool, forceNew: Bool, latestActivity: Bool = false) async throws -> Snapshot {
        try Task.checkCancellation()
        guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw Failure.invalidKey }
        let digest = SHA256.hash(data: Data(key.utf8))
        if fingerprint != digest {
            clear()
            fingerprint = digest
        }
        if let retryAfter, retryAfter > .now { throw Failure.rateLimited(retryAfter) }
        guard active == nil else { throw CancellationError() }
        let requestID = UUID()
        active = requestID
        defer { if active == requestID { active = nil } }
        if forceNew { priorReadings = nil }
        if forceNew || (access?.until ?? .distantPast) <= .now {
            access = nil
            route = nil
        }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 90
        let session = transport ?? URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { if transport == nil { session.invalidateAndCancel() } }

        func checkActive() throws {
            try Task.checkCancellation()
            guard active == requestID else { throw CancellationError() }
        }
        func load(_ path: String, auth: String, method: String) async throws -> Data {
            try checkActive()
            guard let url = URL(string: "https://personal.connectapi.garmin.com" + path),
                  !auth.contains(where: { $0.isNewline }) else { throw Failure.response }
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.setValue(auth, forHTTPHeaderField: "Authorization")
            let stage = RequestStage(path)
            req.setValue(stage.accept, forHTTPHeaderField: "Accept")
            let data: Data
            let response: URLResponse
            do { (data, response) = try await session.data(for: req) }
            catch let error as URLError { throw Failure.network(stage, error.code) }
            try checkActive()
            guard let http = response as? HTTPURLResponse else { throw Failure.response }
            switch http.statusCode {
            case 200..<300: return data
            case 401: throw Failure.unauthorized
            case 403: throw stage == .login ? Failure.unauthorized : Failure.permission(stage)
            case 429, 503:
                if http.statusCode == 503 && http.value(forHTTPHeaderField: "Retry-After") == nil { throw Failure.http(stage, 503) }
                let date = Self.retryDate(http.value(forHTTPHeaderField: "Retry-After"))
                retryAfter = date
                throw Failure.rateLimited(date)
            default: throw Failure.http(stage, http.statusCode)
            }
        }
        // An expired cached bearer gets exactly one replacement, even if a
        // downstream endpoint rejects it. A rejected fresh bearer stops the poll.
        var canRenew = access != nil
        func authorized(_ path: String) async throws -> Data {
            while true {
                try checkActive()
                if access == nil {
                    let bytes = try await load("/personalapitoken-service/personal-api/personal-api-key/token",
                                               auth: "ApiKey " + key, method: "POST")
                    try checkActive()
                    access = try Self.parseToken(bytes)
                }
                guard let access else { throw Failure.unauthorized }
                do {
                    return try await load(path, auth: "Bearer " + access.token, method: "GET")
                } catch Failure.unauthorized {
                    try checkActive()
                    self.access = nil
                    route = nil
                    guard canRenew else { throw Failure.unauthorized }
                    canRenew = false
                }
            }
        }
        func runsPage(_ path: String) async throws -> [Run] {
            let bytes = try await authorized(path)
            if bytes.isEmpty { return [] }
            guard let items = try? JSONDecoder().decode([Run].self, from: bytes),
                  items.allSatisfy({ $0.startTimeLocal.count >= 10 }) else { throw Failure.activityFormat }
            return items
        }
        var recoveryIssues: [RecoveryIssue] = []
        func optionalData(_ path: String, reading: String? = nil) async throws -> Data? {
            do { return try await authorized(path) }
            catch Failure.rateLimited(let date) { throw Failure.rateLimited(date) }
            catch Failure.unauthorized { throw Failure.unauthorized }
            catch Failure.tokenFormat { throw Failure.tokenFormat }
            catch Failure.expiredToken { throw Failure.expiredToken }
            catch Failure.http(.login, let code) { throw Failure.http(.login, code) }
            catch Failure.network(.login, let code) { throw Failure.network(.login, code) }
            catch {
                try checkActive()
                if let reading {
                    let reason: String
                    switch error {
                    case Failure.permission: reason = "Permission denied"
                    case Failure.http(_, let code): reason = "HTTP \(code)"
                    case Failure.network: reason = "Network error"
                    default: reason = "Unreadable response"
                    }
                    recoveryIssues.append(RecoveryIssue(reading: reading, reason: reason))
                }
                return nil
            }
        }
        func reading<T: Decodable>(_ name: String, _ path: String) async throws -> T? {
            guard let bytes = try await optionalData(path, reading: name), !bytes.isEmpty else { return nil }
            do { return try JSONDecoder().decode(T?.self, from: bytes) }
            catch {
                recoveryIssues.append(RecoveryIssue(reading: name, reason: "Unreadable response"))
                return nil
            }
        }
        let now = Date()
        let days = Snapshot.dates(now)
        let today = days.last!
        let yesterday = Snapshot.previousDay(now)
        let path = "/activitylist-service/activities/search/activities?activityType=running&endDate=" + today
        var recent: [Run] = []
        var seen = Set<Int64>()
        for page in 0..<5 {
            let batch = try await runsPage(path + "&startDate=" + days[0] + "&start=\(recent.count)&limit=99")
            for run in batch {
                guard let id = run.activityId else {
                    if page > 0 { throw Failure.incomplete }
                    continue
                }
                guard seen.insert(id).inserted else { throw Failure.incomplete }
            }
            recent += batch
            if batch.count < 99 { break }
            if page == 4 { throw Failure.incomplete }
        }
        // Keep the Monday total independent of the single optional cross-sport lookup.
        var headline: Run?
        if latestActivity {
            let allSports = "/activitylist-service/activities/search/activities?endDate=" + today
                + "&start=0&limit=1&sortBy=startLocal&sortOrder=desc"
            headline = try await runsPage(allSports).first
            if headline?.activityType?.typeKey == nil { headline?.activityType = .init(typeKey: "workout") }
        } else if recent.isEmpty {
            recent = try await runsPage(path + "&start=0&limit=1")
        }
        let heartPath = "/usersummary-service/usersummary/daily?calendarDate="
        let sleepPath = "/sleep-service/sleep/dailySleep?date="
        let hrvPath = "/hrv-service/hrv/"
        let daily: Daily? = try await reading("Resting HR", heartPath + today)
        let sleep: Sleep? = try await reading("Sleep score", sleepPath + today)
        let night: HRV? = try await reading("HRV", hrvPath + today)
        try checkActive()
        var summary = Snapshot.build(now: now, runs: recent, daily: daily, sleep: sleep,
                                     sample: false, hrv: night?.hrvSummary?.lastNightAvg)
        if latestActivity {
            summary.latestActivity = true
            summary.last = headline
        }
        if summary.last?.miles != nil { summary.last?.averageHR = nil }
        let id = summary.last?.activityId
        summary.last?.activityId = nil

        // A day starts before Garmin normally has overnight readings. Only
        // backfill absent fields, and never hide auth, transport or format errors.
        var prior = priorReadings ?? PriorReadings(day: yesterday)
        if prior.day != yesterday { prior = PriorReadings(day: yesterday) }
        func canBackfill(_ name: String) -> Bool {
            !recoveryIssues.contains { $0.reading == name }
        }
        if summary.heart == nil && canBackfill("Resting HR") {
            if prior.heart == nil {
                let record: Daily? = try await reading("Resting HR", heartPath + yesterday)
                prior.heart = record?.restingHeartRate.flatMap { (1...255).contains($0) ? $0 : nil }
            }
            if let value = prior.heart { summary.heart = value; summary.heartDay = yesterday }
        }
        if summary.hrv == nil && canBackfill("HRV") {
            if prior.hrv == nil {
                let record: HRV? = try await reading("HRV", hrvPath + yesterday)
                prior.hrv = record?.hrvSummary?.lastNightAvg.flatMap { $0 > 0 ? $0 : nil }
            }
            if let value = prior.hrv { summary.hrv = value; summary.hrvDay = yesterday }
        }
        if summary.sleepScore == nil && canBackfill("Sleep score") {
            if prior.score == nil {
                let record: Sleep? = try await reading("Sleep score", sleepPath + yesterday)
                prior.score = record?.overall
            }
            if let value = prior.score { summary.sleepScore = value; summary.sleepScoreDay = yesterday }
        }
        try checkActive()
        priorReadings = prior
        summary.recoveryIssues = recoveryIssues.isEmpty ? nil : recoveryIssues
        guard summary.last?.canHaveRoute == true, let id, id > 0 else {
            route = nil
            return summary
        }
        summary.routeIdentity = Data(SHA256.hash(data: Data("run/\(id)".utf8)))
        if let route, route.id == id, (route.map != nil) == streets {
            summary.track = route.track
            summary.streetMap = route.map
            return summary
        }
        route = nil
        guard let file = try await optionalData("/download-service/files/activity/\(id)"),
              let points = try? Route.points(file) else { return summary }
        try checkActive()
        summary = await Route.draw(points, streets: streets, into: summary)
        try checkActive()
        if let track = summary.track { route = RouteCache(id: id, track: track, map: summary.streetMap) }
        return summary
    }

    static func retryDate(_ header: String?, now: Date = .now) -> Date {
        let value = header?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let seconds = UInt32(value), seconds > 0 {
            return now.addingTimeInterval(TimeInterval(seconds))
        }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        if let date = parser.date(from: value), date > now { return date }
        return now.addingTimeInterval(1800)
    }
}

import MapKit
import Compression
import zlib

// Only the activity's route is retained. No archive entries are written to disk.
enum Route {
    typealias Location = CLLocationCoordinate2D
    private struct Cursor {
        let data: [UInt8]
        var i = 0
        mutating func number(_ count: Int, big: Bool = false) throws -> Int {
            guard i >= 0, count <= 4, i + count <= data.count else { throw Failure.incomplete }
            var n = 0
            for j in 0..<count { n |= Int(data[i+j]) << (8 * (big ? count-1-j : j)) }
            i += count
            return n
        }
    }

    static func points(_ input: Data) throws -> [Location] {
        guard input.count <= 20_000_000 else { throw Failure.incomplete }
        let bytes = [UInt8](input)
        if bytes.starts(with: [80,75,3,4]) { return try fit(unzip(bytes)) }
        return try fit(bytes)
    }

    // Normal single-activity ZIP, including data descriptors. Use central sizes and CRC.
    private static func unzip(_ b: [UInt8]) throws -> [UInt8] {
        guard b.count >= 22 else { throw Failure.incomplete }
        var end = Cursor(data: b, i: b.count-22)
        guard try end.number(4) == 0x06054b50 else { throw Failure.incomplete }
        end.i += 6
        let count = try end.number(2)
        end.i += 4
        var directory = Cursor(data: b, i: try end.number(4))
        for _ in 0..<min(32,count) {
            guard try directory.number(4) == 0x02014b50 else { throw Failure.incomplete }
            directory.i += 6
            let method = try directory.number(2)
            directory.i += 4
            let crc = try directory.number(4)
            let packed = try directory.number(4)
            let size = try directory.number(4)
            let names = try directory.number(2)
            let extra = try directory.number(2)
            let comment = try directory.number(2)
            directory.i += 8
            var file = Cursor(data: b, i: try directory.number(4))
            let start = directory.i
            directory.i += names + extra + comment
            guard directory.i <= b.count else { throw Failure.incomplete }
            guard String(decoding: b[start..<start+names], as: UTF8.self).lowercased().hasSuffix(".fit") else { continue }
            guard try file.number(4) == 0x04034b50, size > 0, size <= 32_000_000, packed > 0 else { throw Failure.incomplete }
            file.i += 22
            let nameSize = try file.number(2)
            let extraSize = try file.number(2)
            let offset = file.i + nameSize + extraSize
            guard offset + packed <= b.count else { throw Failure.incomplete }
            let source = Array(b[offset..<offset+packed])
            var result: [UInt8]
            if method == 0 { result = source }
            else if method == 8 {
                result = [UInt8](repeating: 0, count: size+1)
                let written = compression_decode_buffer(&result, size+1, source, packed, nil, COMPRESSION_ZLIB)
                guard written == size else { throw Failure.incomplete }
                result.removeLast()
            } else { throw Failure.incomplete }
            guard result.count == size, crc32(0, result, UInt32(size)) == crc else { throw Failure.incomplete }
            return result
        }
        throw Failure.incomplete
    }

    private struct Definition {
        let big: Bool
        let message: Int
        var length = 0
        var latitude: Int?
        var longitude: Int?
    }

    // FIT Record message 20 stores signed latitude/longitude in semicircles.
    private static func fit(_ b: [UInt8]) throws -> [Location] {
        guard b.count >= 14, [12,14].contains(b[0]), Array(b[8..<12]) == Array(".FIT".utf8) else { throw Failure.incomplete }
        var c = Cursor(data: b, i: 4)
        let end = Int(b[0]) + (try c.number(4))
        guard end + 2 <= b.count else { throw Failure.incomplete }
        c.i = Int(b[0])
        var definitions: [Int:Definition] = [:]
        var route: [Location] = []
        while c.i < end {
            let h = try c.number(1)
            let compressed = h & 128 != 0
            let local = compressed ? (h >> 5) & 3 : h & 15
            if !compressed && h & 64 != 0 {
                c.i += 1
                let big = try c.number(1) == 1
                var def = Definition(big: big, message: try c.number(2, big: big))
                for section in 0..<(h & 32 == 0 ? 1 : 2) {
                    let count = try c.number(1)
                    for _ in 0..<count {
                        let id = try c.number(1)
                        let length = try c.number(1)
                        let base = try c.number(1)
                        if section == 0 && length == 4 && base & 31 == 5 {
                            if id == 0 { def.latitude = def.length }
                            if id == 1 { def.longitude = def.length }
                        }
                        def.length += length
                    }
                }
                definitions[local] = def
            } else {
                guard let def = definitions[local], c.i + def.length <= end else { throw Failure.incomplete }
                if def.message == 20, let a = def.latitude, let o = def.longitude {
                    func degrees(_ offset: Int) throws -> Double {
                        var field = Cursor(data: b, i: c.i + offset)
                        let n = Int32(truncatingIfNeeded: try field.number(4, big: def.big))
                        return n == .max ? .nan : Double(n) * 180 / 2147483648
                    }
                    let ll = try Location(latitude: degrees(a), longitude: degrees(o))
                    if CLLocationCoordinate2DIsValid(ll) { route.append(ll) }
                    guard route.count <= 300_000 else { throw Failure.incomplete }
                }
                c.i += def.length
            }
        }
        guard c.i == end, route.count > 1 else { throw Failure.incomplete }
        return route
    }

    @MainActor
    static func draw(_ locations: [Location], streets: Bool, into summary: Snapshot) async -> Snapshot {
        var result = summary
        guard locations.count > 1 else { return result }
        let last = locations.count - 1
        let count = min(600,locations.count)
        let points = (0..<count).map { locations[$0 * last / (count-1)] }
        let flat = points.map { MKMapPoint($0) }
        let xs = flat.map(\.x), ys = flat.map(\.y)
        let x = xs.min()!, y = ys.min()!
        let width = xs.max()! - x, height = ys.max()! - y
        let side = max(width/2,height)*1.28
        guard side > 0, side.isFinite else { return result }
        let rect = MKMapRect(x: x + width/2 - side, y: y + height/2 - side/2, width: 2*side, height: side)
        result.track = flat.map { TrackPoint(($0.x-rect.minX)/rect.width, ($0.y-rect.minY)/rect.height) }
        guard streets else { return result }
        let options = MKMapSnapshotter.Options()
        options.size = CGSize(width: 240, height: 120)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        options.mapRect = rect
        if let snap = await StreetSnapshot().request(options),
           let tiff = snap.image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
           let data = bitmap.representation(using: .png, properties: [:]),
           Snapshot.decodeStreets(data) != nil {
            result.streetMap = data
            let north = snap.point(for: MKMapPoint(x: rect.midX, y: rect.minY).coordinate)
            let south = snap.point(for: MKMapPoint(x: rect.midX, y: rect.maxY).coordinate)
            result.track = points.map {
                let p = snap.point(for: $0)
                let fraction = p.y / snap.image.size.height
                return TrackPoint(p.x / snap.image.size.width, north.y > south.y ? 1 - fraction : fraction)
            }
        }
        return result
    }
}

// MapKit can defer a snapshot while the window is closed. Never hold the
// entire Garmin sync open waiting for map tiles.
@MainActor
private final class StreetSnapshot {
    private var pending: CheckedContinuation<MKMapSnapshotter.Snapshot?, Never>?
    private var timer: Task<Void, Never>?
    private var renderer: MKMapSnapshotter?

    func request(_ options: MKMapSnapshotter.Options) async -> MKMapSnapshotter.Snapshot? {
        await withCheckedContinuation { continuation in
            pending = continuation
            renderer = MKMapSnapshotter(options: options)
            timer = Task {
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                finish(nil)
            }
            renderer?.start { [weak self] snap, _ in
                Task { @MainActor in self?.finish(snap) }
            }
        }
    }

    private func finish(_ snapshot: MKMapSnapshotter.Snapshot?) {
        guard let continuation = pending else { return }
        pending = nil
        timer?.cancel()
        timer = nil
        if snapshot == nil { renderer?.cancel() }
        renderer = nil
        continuation.resume(returning: snapshot)
    }
}
