import Darwin
import Foundation
import ImageIO

struct Run: Codable {
    struct ActivityType: Codable {
        let typeKey: String?
    }
    let startTimeLocal: String
    let distance: Double?
    let duration: Double?
    var activityId: Int64?
    var activityType: ActivityType?
    var hasPolyline: Bool?
    var averageHR: Double?

    var sport: String {
        (activityType?.typeKey ?? "running").lowercased().replacingOccurrences(of: "-", with: "_")
    }
    var isTreadmill: Bool { sport.contains("treadmill") }
    var canHaveRoute: Bool {
        guard !isTreadmill, hasPolyline != false else { return false }
        if hasPolyline == true { return true }
        return !sport.contains("indoor") &&
            !["strength_training", "yoga", "pilates", "pool_swimming", "lap_swimming",
              "elliptical", "stair_climbing", "cardio", "breathwork", "meditation"].contains(sport)
    }
    var isRide: Bool { sport.contains("cycl") || sport.contains("biking") || sport.contains("bike") }
    var isSwim: Bool { sport.contains("swim") }
    var title: String {
        if isTreadmill { return "Treadmill" }
        switch sport {
        case "running": return "Run"
        case "indoor_running", "indoor_track": return "Indoor run"
        case "track_running": return "Track run"
        case "trail_running": return "Trail run"
        case "virtual_run", "virtual_running": return "Virtual run"
        case "cycling", "road_biking", "road_cycling": return "Ride"
        case "mountain_biking": return "MTB ride"
        case "indoor_cycling": return "Indoor ride"
        case "walking": return "Walk"
        case "hiking": return "Hike"
        case "lap_swimming", "pool_swimming": return "Pool swim"
        case "open_water_swimming": return "Open water"
        case "strength_training": return "Strength"
        case "indoor_rowing": return "Indoor row"
        case "fitness_equipment", "other", "generic", "", "workout": return "Workout"
        case "hiit": return "HIIT"
        default: return sport.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
    var symbol: String {
        if isRide { return "bicycle" }
        if isSwim { return "figure.pool.swim" }
        if isTreadmill || sport.contains("run") || sport == "indoor_track" { return "figure.run" }
        switch sport {
        case "walking", "hiking": return "figure.walk"
        case "strength_training": return "dumbbell.fill"
        case "yoga": return "figure.yoga"
        case "rowing", "indoor_rowing": return "figure.rower"
        default: return "figure.mixed.cardio"
        }
    }
    var meanHeart: Int? {
        guard let averageHR, (1...255).contains(averageHR) else { return nil }
        return Int(averageHR.rounded())
    }
    func distanceUnit(_ units: RunUnits) -> String {
        isSwim ? (units == .miles ? "yd" : "m") : units.symbol
    }
    func distanceValue(_ units: RunUnits) -> String {
        guard let miles else { return "—" }
        let value = isSwim ? miles * (units == .miles ? 1760 : 1609.344) : units.convert(miles: miles)
        return value.formatted(.number.precision(.fractionLength(isSwim ? 0 : 2)))
    }
    func rate(_ units: RunUnits) -> (value: String, unit: String) {
        if isRide || sport.contains("skiing") || sport.contains("skating") {
            let suffix = units == .miles ? "mph" : "km/h"
            guard let miles, let seconds else { return ("—", suffix) }
            return ((units.convert(miles: miles) * 3600 / seconds).formatted(.number.precision(.fractionLength(1))), suffix)
        }
        if isSwim {
            let suffix = "/100 " + distanceUnit(units)
            guard let miles, let seconds else { return ("—", suffix) }
            let pace = seconds * 100 / (miles * (units == .miles ? 1760 : 1609.344))
            return (pace < 6000 ? clock(pace) : "—", suffix)
        }
        return (pace(in: units), "/" + units.symbol)
    }

    var miles: Double? { distance.flatMap { $0 > 0 && $0 < 1e7 ? $0 / 1609.344 : nil } }
    var seconds: Double? { duration.flatMap { $0 > 0 && $0 < 1e8 ? $0 : nil } }
    var pace: String { pace(in: .miles) }
    func pace(in units: RunUnits) -> String {
        guard let miles, let seconds else { return "—" }
        let pace = seconds / units.convert(miles: miles)
        return pace < 6000 ? clock(pace) : "—"
    }
    var time: String { seconds.map(clock) ?? "—" }

    private func clock(_ value: Double) -> String {
        let n = Int(value.rounded())
        return n >= 3600 ? String(format: "%d:%02d:%02d", n/3600, n/60%60, n%60)
                         : String(format: "%d:%02d", n/60, n%60)
    }
}

struct Daily: Decodable {
    let restingHeartRate: Int?
    let bodyBatteryMostRecentValue: Int?
}
struct Sleep: Decodable {
    struct Score: Decodable { let value: Int?; var qualifierKey: String? }
    let sleepTimeSeconds: Int?
    var sleepScores: [String: Score]?
    var overall: Int? {
        guard let item = sleepScores?.first(where: { $0.key.lowercased() == "overall" })?.value,
              item.qualifierKey?.uppercased() != "INVALID", let n = item.value, (0...100).contains(n) else { return nil }
        return n
    }
}
struct HRV: Decodable {
    struct Summary: Decodable { let lastNightAvg: Int? }
    let hrvSummary: Summary?
}
struct TrackPoint: Codable {
    let x: Double
    let y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

// Local UI labels only. Never retain error bodies, requests, or credentials.
struct RecoveryIssue: Codable, Equatable {
    let reading: String
    let reason: String
}

struct Snapshot: Codable {
    let sample: Bool
    let updated: Date
    var last: Run?
    var week: [Double?]
    var heart: Int?
    let battery: Int?
    let sleepMinutes: Int?

    var hrv: Int?
    var sleepScore: Int?
    var track: [TrackPoint]?
    var streetMap: Data?
    var routeIdentity: Data?
    var recoveryIssues: [RecoveryIssue]?
    // A non-nil date identifies an earlier reading. Today's readings use updated.
    var heartDay: String?
    var hrvDay: String?
    var sleepScoreDay: String?
    // Community sends its render choice inside the same widget payload.
    var renderStyle: String?
    // Absent on snapshots written before the all-sports option.
    var latestActivity: Bool?

    var hasRoute: Bool {
        guard last?.canHaveRoute == true, let track, let first = track.first,
              track.count > 1, track.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return false }
        return track.contains { $0.x != first.x || $0.y != first.y }
    }

    var availability: [String] {
        guard !sample else { return [] }
        var notes: [String] = []
        if let total {
            let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
            notes.append("This week  ·  \(total.formatted(format)) mi")
        }
        if let day = heartDay ?? hrvDay ?? sleepScoreDay {
            let prior = [("Resting HR", heartDay), ("HRV", hrvDay), ("Sleep score", sleepScoreDay)]
                .compactMap { $0.1 == day ? $0.0 : nil }
            notes.append("Latest available · \(Self.dateLabel(day)) · " + prior.joined(separator: ", "))
        }
        let issues = recoveryIssues ?? []
        let absent = [("Resting HR", heart), ("HRV", hrv), ("Sleep score", sleepScore)]
            .compactMap { title, value in
                value == nil && !issues.contains(where: { $0.reading == title }) ? title : nil
            }
        if !absent.isEmpty {
            let day = updated.formatted(.dateTime.month(.abbreviated).day())
            notes.append("No reading for \(day) · " + absent.joined(separator: ", "))
        }
        if !issues.isEmpty {
            let reasons = issues.map { "\($0.reading) (\($0.reason))" }.joined(separator: ", ")
            notes.append("Couldn’t load " + reasons)
        }
        return notes
    }

    // A successful MapKit callback can still contain an empty tile surface.
    // Check the decoded pixels before replacing a working map.
    static func decodeStreets(_ bytes: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              image.width > 1, image.height > 1 else { return nil }
        let width = 80, height = 40
        guard let gray = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                   bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = gray.data else { return nil }
        gray.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height)
        guard let low = pixels.min(), let high = pixels.max(), high - low >= 4 else { return nil }
        return image
    }

    var streetImage: CGImage? {
        guard hasRoute else { return nil }
        return streetMap.flatMap(Self.decodeStreets)
    }

    // Map pixels and overlay coordinates must come from the same projection.
    mutating func keepMapIfSameRun(as prior: Snapshot?) {
        guard last?.canHaveRoute == true else {
            track = nil
            streetMap = nil
            routeIdentity = nil
            return
        }
        guard !sample, streetImage == nil else { return }
        streetMap = nil
        guard let routeIdentity,
              let prior, !prior.sample, prior.routeIdentity == routeIdentity,
              let last, let old = prior.last, last.startTimeLocal == old.startTimeLocal,
              last.distance == old.distance, last.duration == old.duration,
              prior.streetImage != nil else { return }
        track = prior.track
        streetMap = prior.streetMap
    }

    var expires: Date {
        min(updated.addingTimeInterval(6 * 3600), Calendar.current.dateInterval(of: .day, for: updated)!.end)
    }
    var total: Double? {
        guard !week.isEmpty, week.allSatisfy({ $0 != nil }) else { return nil }
        return week.compactMap { $0 }.reduce(0,+)
    }
    // A Sunday snapshot can outlive the calendar week if the Mac is offline.
    var weekEnd: Date { Self.calendar.dateInterval(of: .weekOfYear, for: updated)!.end }
    func weeklyTotal(at date: Date) -> Double? { date < weekEnd ? total : nil }
    static func dateLabel(_ day: String, compact: Bool = false) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        parser.timeZone = .current
        guard let date = parser.date(from: day) else { return day }
        return compact ? date.formatted(.dateTime.weekday(.abbreviated)) : date.formatted(.dateTime.month(.abbreviated).day())
    }

    private static var calendar: Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        return cal
    }

    static func previousDay(_ now: Date) -> String {
        let cal = calendar
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        return dates(yesterday).last!
    }

    static func dates(_ now: Date) -> [String] {
        let cal = calendar
        let monday = cal.dateInterval(of: .weekOfYear, for: now)!.start
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = cal.timeZone
        format.dateFormat = "yyyy-MM-dd"
        return (0..<7).compactMap {
            guard let day = cal.date(byAdding: .day, value: $0, to: monday), day <= now else { return nil }
            return format.string(from: day)
        }
    }

    static func build(now: Date, runs: [Run], daily: Daily?, sleep: Sleep?, sample: Bool, hrv: Int? = nil) -> Self {
        let days = dates(now)
        let valid = runs.filter { String($0.startTimeLocal.prefix(10)) <= days.last! }
        let week: [Double?] = days.map { day in
            let onDay = valid.filter { $0.startTimeLocal.hasPrefix(day) }
            guard onDay.allSatisfy({ $0.miles != nil }) else { return nil }
            return onDay.compactMap(\.miles).reduce(0,+)
        }
        return Self(sample: sample, updated: now,
                    last: valid.max { $0.startTimeLocal < $1.startTimeLocal }, week: week,
                    heart: daily?.restingHeartRate.flatMap { (1...255).contains($0) ? $0 : nil },
                    battery: sample ? daily?.bodyBatteryMostRecentValue.flatMap { (0...100).contains($0) ? $0 : nil } : nil,
                    sleepMinutes: sample ? sleep?.sleepTimeSeconds.flatMap { (1...86400).contains($0) ? $0/60 : nil } : nil,
                    hrv: hrv.flatMap { $0 > 0 ? $0 : nil }, sleepScore: sleep?.overall)
    }

    enum Example: String, CaseIterable {
        case complete = "Outdoor run", treadmill = "Treadmill", noGPS = "Run without GPS"
        case ride = "Ride", strength = "Strength", missing = "Missing", stale = "Stale"
    }
    static func fixture(_ mode: Example = .complete, now: Date = .now) -> Self {
        let date = mode == .stale ? now.addingTimeInterval(-86400) : now
        let days = dates(date)
        let runs = days.enumerated().compactMap { i, day -> Run? in
            let miles = day == days.last ? 6.24 : [3.5,0,5.1,4.2,0,8.4][i]
            return miles == 0 ? nil : Run(startTimeLocal: day + " 00:00:00", distance: miles*1609.344, duration: miles*467)
        }
        if mode == .missing {
            return Self(sample: true, updated: date, last: nil, week: [], heart: nil, battery: nil, sleepMinutes: nil)
        }
        var result = build(now: date, runs: runs, daily: Daily(restingHeartRate: 48, bodyBatteryMostRecentValue: 82),
                     sleep: Sleep(sleepTimeSeconds: 27720, sleepScores: ["overall": .init(value: 91)]),
                     sample: true, hrv: 64)
        switch mode {
        case .treadmill, .noGPS:
            result.last?.activityType = .init(typeKey: mode == .treadmill ? "treadmill_running" : "running")
            result.last?.hasPolyline = false
            return result
        case .strength, .ride:
            result.latestActivity = true
            result.last = Run(startTimeLocal: days.last! + " 12:00:00",
                              distance: mode == .ride ? 18.6 * 1609.344 : nil,
                              duration: mode == .ride ? 3720 : 2580,
                              activityType: .init(typeKey: mode == .ride ? "cycling" : "strength_training"),
                              hasPolyline: mode == .ride, averageHR: 124)
            if mode == .strength { return result }
        default: break
        }
        result.track = [[12,49],[18,43],[27,42],[31,33],[36,29],[42,32],[51,26],[54,19],[63,14],[68,17],[77,12],[92,8],[97,12],[109,9],[118,16],[116,23],[101,29],[99,38],[92,43],[80,40],[71,44],[67,52],[58,55],[52,49],[40,54],[30,51],[25,56],[17,54]].map { TrackPoint(Double($0[0])/130, Double($0[1])/64) }
        return result
    }
}

struct Store {
#if COMMUNITY
    static let kind = "GarminMacWidgetCommunity"
    static let displayName = "Garmin Mac Widget Community"
    static let scheme = "garminmacwidget-community"
    // This variant has its own sandbox entitlements. It never tries to open
    // the signed edition's App Group or Keychain service.
    init() {
        let isHost = Bundle.main.bundleIdentifier == "io.github.alecchoi.GarminMacWidget.community"
        self.init(directory: CommunityFiles.directory(create: isHost), privateFiles: true)
    }
#else
    static let kind = "GarminMacWidget"
    static let displayName = "Garmin Mac Widget"
    static let scheme = "garminmacwidget"
    init() {
        // A misconfigured team build must never fall back to a different store.
        guard let group = Bundle.main.object(forInfoDictionaryKey: "GarminAppGroup") as? String,
              !group.isEmpty, !group.hasPrefix("unsigned."), !group.contains("$(") else {
            self.init(directory: nil)
            return
        }
        self.init(directory: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group))
    }
#endif
    let file: URL?
    let privateFiles: Bool

    init(directory: URL?, privateFiles: Bool = false) {
        self.privateFiles = privateFiles
        file = directory?.appending(path: "summary-v1.json")
    }
    func data(at url: URL) throws -> Data {
        if privateFiles { return try CommunityFiles.read(url) }
        return try Data(contentsOf: url)
    }
    func write(_ data: Data, to url: URL, createOnly: Bool = false) throws {
        if privateFiles { try CommunityFiles.write(data, to: url, createOnly: createOnly) }
        else { try data.write(to: url, options: createOnly ? .withoutOverwriting : .atomic) }
    }
    func read() -> Snapshot? {
        guard let file, let data = try? data(at: file) else { return nil }
        guard let saved = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        if saved.sample && saved.last?.canHaveRoute == true && saved.track == nil && saved.last?.activityType == nil {
            var legacy = Snapshot.fixture(now: saved.updated)
            legacy.renderStyle = saved.renderStyle
            return legacy
        }
        return saved
    }
    func save(_ value: Snapshot, createOnly: Bool = false) throws {
        guard let file else { throw CocoaError(.fileWriteNoPermission) }
        var payload = value
        if privateFiles && !createOnly { payload.renderStyle = read()?.renderStyle }
        try write(JSONEncoder().encode(payload), to: file, createOnly: createOnly)
    }
}

// Community distribution has no Apple signing team. Both targets stay
// sandboxed with access to one private directory. Only the host can write.
enum CommunityFiles {
#if COMMUNITY
    static func directory(create: Bool) -> URL? {
        var user = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: max(16384, sysconf(_SC_GETPW_R_SIZE_MAX)))
        let home = buffer.withUnsafeMutableBufferPointer { bytes -> String? in
            guard getpwuid_r(getuid(), &user, bytes.baseAddress, bytes.count, &result) == 0,
                  result != nil, let path = user.pw_dir else { return nil }
            return String(cString: path)
        }
        guard let home, home.hasPrefix("/") else { return nil }
        let folder = URL(fileURLWithPath: home, isDirectory: true)
            .appending(path: "Library/Application Support/Garmin Mac Widget Shared", directoryHint: .isDirectory)
        return prepare(folder, create: create) ? folder : nil
    }
#endif

    static func prepare(_ dir: URL, create: Bool) -> Bool {
        if create && mkdir(dir.path, 0o700) != 0 && errno != EEXIST { return false }
        var info = stat()
        return lstat(dir.path, &info) == 0 && info.st_uid == getuid()
            && info.st_mode & S_IFMT == S_IFDIR && info.st_mode & 0o777 == 0o700
    }

    static func read(_ url: URL) throws -> Data {
        guard prepare(url.deletingLastPathComponent(), create: false) else { throw CocoaError(.fileReadNoPermission) }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
              info.st_size <= 8_388_608 else { throw CocoaError(.fileReadNoPermission) }
        return try handle.readToEnd() ?? Data()
    }

    static func write(_ data: Data, to url: URL, createOnly: Bool) throws {
        let dir = url.deletingLastPathComponent()
        guard data.count <= 8_388_608, prepare(dir, create: false) else { throw CocoaError(.fileWriteNoPermission) }
        let temp = dir.appending(path: "." + UUID().uuidString)
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { _ = unlink(temp.path) }
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        // Rename replaces the directory entry without following the destination.
        guard renamex_np(temp.path, url.path, createOnly ? UInt32(RENAME_EXCL) : 0) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
