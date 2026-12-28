import SwiftUI
import WidgetKit

@main
struct Proof {
    @MainActor static func main() async throws {
        try await TransportTests.run()
        try await RawTokenTests.run()
        try await RecoveryTests.run()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureProtocol.self]
        let fixtureSession = URLSession(configuration: config)
        let run = try await Garmin.fetch(UUID().uuidString, streets: false, transport: fixtureSession)
        precondition(run.hrv == 72 && run.heart == 49 && run.sleepScore == 88)
        precondition(run.track?.count == 3 && run.last?.activityId == nil && run.streetMap == nil)
        precondition(run.last?.pace == "8:00" && run.total == 1)
        precondition(run.track!.first!.y > run.track!.last!.y)
        precondition((try? Route.points(Data(FixtureProtocol.archive.prefix(32)))) == nil)
        precondition(Sleep(sleepTimeSeconds: nil, sleepScores: ["overall": .init(value: 200)]).overall == nil)
        print("PASS simulated sync, ZIP/FIT route, weekly miles, HRV, sleep score, resting heart rate")
        let dir = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
        try await checkEditBurst()
        try checkStyles(in: dir)
        try renderLabelChoices(in: dir)
        try checkCommunity(in: dir)
        try await streetRecovery(run, in: dir)
        try await ConnectionTests.run(in: dir)
        try await AutomaticTests.run(in: dir)
        let store = Store(directory: dir)
        let provider = Provider(store: store)
        let now = Date()
        precondition(provider.timeline(now: now).entries.first?.snapshot == nil)
        let session = Session(store: store)
        var reloads = 0
        for mode in Snapshot.Example.allCases {
            session.publish(.fixture(mode, now: now)) { reloads += 1 }
            let timeline = provider.timeline(now: now)
            let first = timeline.entries[0]
            let saved = first.snapshot!
            precondition(saved.sample && (saved.last == nil) == (mode == .missing))
            let expected = Snapshot.fixture(mode, now: now)
            precondition(saved.last?.sport == expected.last?.sport && saved.hasRoute == expected.hasRoute)
            precondition(saved.last?.time == expected.last?.time && saved.latestActivity == expected.latestActivity)
            precondition(saved.week == expected.week && saved.last?.hasPolyline == expected.last?.hasPolyline)
            precondition(timeline.entries.count == (mode == .stale ? 1 : 2))
            if mode == .complete {
                precondition(saved.last?.pace == "7:47" && saved.last?.time == "48:34")
                precondition(saved.heart == 48 && saved.sleepMinutes == 462 && saved.battery == 82)
                precondition(timeline.entries[1].date == saved.expires)
                try render(Home(store: store).padding(8).background(.background), "Host", dir)
                let edited = GarminDisplayIntent()
                edited.units = .kilometers
                edited.recovery = .sleepScore
                edited.routeColor = .pink
                let sample = provider.timeline(now: now, options: edited.options).entries[0]
                try grid(sample.snapshot!, "Edited", sample.date, dir, options: sample.options)
            }
            try grid(saved, mode.rawValue, now, dir)
            if mode == .complete {
                var dated = saved
                let yesterday = Snapshot.previousDay(now)
                dated.heartDay = yesterday
                dated.hrvDay = yesterday
                dated.sleepScoreDay = yesterday
                try grid(dated, "Prior", now, dir)
                dated.hrv = 126
                try grid(dated, "TripleHRV", now, dir)
                try grid(dated, "Desktop", now, dir, side: 164)
                dated.heart = 101
                dated.sleepScore = 100
                try grid(dated, "Wide", now, dir)
                checkReadingVisibility(dated, now)
                dated.heartDay = nil
                try grid(dated, "Mixed", now, dir)
                checkReadingVisibility(dated, now)
                print("PASS visible mileage, resting HR, three-digit HRV and sleep score in both sizes with shared and mixed dates")
            }
        }
        let long = Snapshot(sample: true, updated: now, last: Run(startTimeLocal: "2026-01-11 12:00:00",
                            distance: 26.2*1609.344, duration: 13512), week: [13, 17, 21, 6.1, 14, 7, 26.2],
                            heart: 101, battery: nil, sleepMinutes: nil, hrv: 124, sleepScore: 100, track: Snapshot.fixture().track)
        try grid(long, "Long", now, dir)
        checkCompactDistance(long, now)
        precondition(reloads == Snapshot.Example.allCases.count)
        try checkActivities(in: dir)
        let sunday = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12))!
        let fixture = Snapshot.fixture(now: sunday)
        precondition(abs(fixture.total! - 27.44) < 0.001)
        precondition(Snapshot.dates(sunday.addingTimeInterval(86400)).count == 1)
        let monday = sunday.addingTimeInterval(86400)
        let newWeek = Snapshot.build(now: monday, runs: [fixture.last!], daily: nil, sleep: nil, sample: false)
        precondition(newWeek.total == 0 && newWeek.last?.distance == fixture.last?.distance)
        precondition(newWeek.availability.first?.hasPrefix("This week") == true)
        precondition(newWeek.availability.last?.contains("Resting HR, HRV, Sleep score") == true)
        precondition(newWeek.heart == nil && newWeek.hrv == nil && newWeek.sleepScore == nil)
        print("PASS Monday resets the weekly total and preserves Sunday’s last run without carrying over recovery")
        let data = Data(#"[{"startTimeLocal":"2026-12-20 08:00:00","distance":1609.344,"duration":3601}]"#.utf8)
        let runs = try JSONDecoder().decode([Run].self, from: data)
        let prior = Snapshot.build(now: sunday, runs: runs, daily: nil, sleep: nil, sample: true)
        precondition(prior.total == 0 && prior.last?.time == "1:00:01" && prior.heart == nil)
        try Data("invalid".utf8).write(to: store.file!)
        precondition(provider.timeline(now: now).entries[0].snapshot == nil)
        Session(store: Store(directory: nil)).publish(fixture) { fatalError("Unexpected reload") }
        print("PASS — host publish, widget timeline, expiry, missing, stale, week boundary, formatting, corrupt and unavailable storage")
    }
    @MainActor private static func checkActivities(in dir: URL) throws {
        let date = Calendar(identifier: .iso8601).date(from: DateComponents(year: 2026, month: 4, day: 11, hour: 12))!
        let treadmill = Snapshot.fixture(.treadmill, now: date)
        let ride = Snapshot.fixture(.ride, now: date)
        let strength = Snapshot.fixture(.strength, now: date)
        precondition(treadmill.last?.isTreadmill == true && treadmill.last?.rate(.miles).value == "7:47")
        precondition(treadmill.last?.rate(.kilometers).value == "4:50" && !treadmill.hasRoute)
        let speed = ride.last!.rate(.miles)
        precondition(speed.unit == "mph" && speed.value == 18.0.formatted(.number.precision(.fractionLength(1))))
        precondition(ride.last?.rate(.kilometers).unit == "km/h" && ride.hasRoute)
        precondition(strength.last?.time == "43:00" && strength.last?.distance == nil && !strength.hasRoute)
        precondition(ride.total == treadmill.total && strength.total == treadmill.total)
        let swim = Run(startTimeLocal: "2026-04-11 12:00:00", distance: 500, duration: 600,
                       activityType: .init(typeKey: "pool_swimming"))
        precondition(swim.distanceUnit(.kilometers) == "m" && swim.distanceUnit(.miles) == "yd")
        precondition(swim.rate(.kilometers) == ("2:00", "/100 m") && swim.rate(.miles) == ("1:50", "/100 yd"))
        let outdoor = Snapshot.fixture(.complete, now: date)
        let previous = Snapshot(sample: false, updated: date, last: outdoor.last, week: outdoor.week,
                                heart: nil, battery: nil, sleepMinutes: nil, track: outdoor.track,
                                streetMap: streetPNG(), routeIdentity: Data([1]))
        precondition(previous.streetImage != nil)
        for mode in [Snapshot.Example.treadmill, .noGPS] {
            var current = previous
            current.last = Snapshot.fixture(mode, now: date).last
            precondition(!current.hasRoute && current.streetImage == nil)
            current.keepMapIfSameRun(as: previous)
            precondition(current.track == nil && current.streetMap == nil && current.routeIdentity == nil)
        }
        let examples: [Snapshot.Example] = [.treadmill, .noGPS, .ride, .strength]
        let gallery = VStack(alignment: .leading, spacing: 16) {
            Text("Sample activities").font(.headline).foregroundStyle(.white)
            ForEach(examples, id: \.self) { mode in
                let sample = Snapshot.fixture(mode, now: date)
                let light = mode == .noGPS || mode == .strength
                let look: RunAppearance = mode == .strength ? .paper : mode == .ride ? .sunset : .track
                let options = WidgetOptions(appearance: look, showLabels: !light)
                HStack(spacing: 16) {
                    ForEach([false, true], id: \.self) { medium in
                        StyledFace(value: sample, now: date, medium: medium, options: options)
                            .frame(width: medium ? 344 : 164, height: 164)
                            .clipShape(.rect(cornerRadius: 22))
                    }
                }.environment(\.colorScheme, light ? .light : .dark)
            }
        }.padding(22).background(Color(red: 0.12, green: 0.15, blue: 0.19))
            .environment(\.locale, Locale(identifier: "en_US"))
        try render(gallery, "Activities", dir)
        print("PASS saved activity samples, pace, speed, duration, swimming units and no stale maps for GPS-free sessions")
    }

    @MainActor private static func renderLabelChoices(in dir: URL) throws {
        let date = Calendar(identifier: .iso8601).date(from: DateComponents(year: 2026, month: 4, day: 11, hour: 12))!
        let sample = Snapshot.fixture(.complete, now: date)
        let gallery = VStack(spacing: 18) {
            ForEach([true, false], id: \.self) { showLabels in
                HStack(spacing: 16) {
                    ForEach([false, true], id: \.self) { medium in
                        Face(value: sample, now: date, medium: medium,
                             options: WidgetOptions(appearance: .clear, showLabels: showLabels))
                            .frame(width: medium ? 344 : 164, height: 164)
                            .background(Paper(appearance: .clear))
                            .clipShape(.rect(cornerRadius: 22))
                    }
                }
            }
        }
        .padding(22)
        .background(Color(red: 0.33, green: 0.41, blue: 0.49))
        .environment(\.colorScheme, .dark)
        .environment(\.locale, Locale(identifier: "en_US"))
        try render(gallery, "Labels", dir)
    }

    // A change in just the last digit must change pixels. This catches
    // truncation that can be invisible in the accessibility tree.
    @MainActor private static func checkReadingVisibility(_ sample: Snapshot, _ now: Date) {
        for medium in [false, true] {
            for options in [WidgetOptions(), WidgetOptions(appearance: .clear),
                            WidgetOptions(appearance: .clear, showLabels: false)] {
                func pixels(_ value: Snapshot) -> Data {
                    let face = Face(value: value, now: now, medium: medium, options: options)
                        .frame(width: medium ? 329 : 155, height: 155)
                        .background(Paper(appearance: options.appearance))
                    let renderer = ImageRenderer(content: face)
                    renderer.scale = 2
                    return NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
                }
                var baseline = sample
                baseline.sleepScore = 91
                let expected = pixels(baseline)
                precondition(expected == pixels(baseline))
                for path in [\Snapshot.heart, \Snapshot.hrv, \Snapshot.sleepScore] {
                    var changed = baseline
                    changed[keyPath: path]! += 1
                    precondition(pixels(changed) != expected, "Hidden recovery value: \(path)")
                }
                var changed = baseline
                changed.week[0]! += 0.1
                precondition(pixels(changed) != expected, "Hidden weekly distance")
            }
        }
    }

    @MainActor private static func checkCompactDistance(_ sample: Snapshot, _ now: Date) {
        // Only the final digit changes: 26.22 → 26.23 mi or 42.20 → 42.21 km.
        let original = sample.last!
        let first = Run(startTimeLocal: original.startTimeLocal, distance: 42_200, duration: 13_512)
        let second = Run(startTimeLocal: original.startTimeLocal, distance: 42_210, duration: 13_512)
        for units in RunUnits.allCases {
            precondition(first.time == second.time && first.pace(in: units) == second.pace(in: units))
            for style in RunAppearance.looks {
                let options = WidgetOptions(units: units, appearance: style)
                for side in [CGFloat(155), CGFloat(164)] {
                    func pixels(_ run: Run) -> Data {
                        var snapshot = sample
                        snapshot.last = run
                        let face = Face(value: snapshot, now: now, medium: false, options: options)
                            .frame(width: side, height: side).background(Paper(appearance: style))
                        let renderer = ImageRenderer(content: face)
                        renderer.scale = 2
                        return NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
                    }
                    let baseline = pixels(first)
                    precondition(baseline == pixels(first))
                    precondition(baseline != pixels(second), "Truncated distance: \(style) \(units) \(side)")
                }
            }
        }
        print("PASS last distance digit visible in all Small styles at 155 and 164 points in miles and kilometers")
    }

    // Synthetic green streets make the image distinguishable from the route stroke and labels.
    @MainActor private static func streetPNG(blank: Bool = false) -> Data {
        let streets = Canvas { context, size in
            guard !blank else { return }
            var grid = Path()
            for x in stride(from: 12, to: 240, by: 24) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: CGFloat(x), y: size.height))
            }
            for y in stride(from: 12, to: 120, by: 24) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: CGFloat(y)))
            }
            context.stroke(grid, with: .color(Color(red: 0, green: 1, blue: 0)), lineWidth: 6)
        }.frame(width: 240, height: 120).background(Color.gray)
        let image = ImageRenderer(content: streets).cgImage!
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    }

    @MainActor private static func raster(_ value: Snapshot, medium: Bool, entry: Entry, scheme: ColorScheme) -> NSBitmapImageRep {
        let face = Face(value: value, now: entry.date, medium: medium, options: entry.options)
            .frame(width: medium ? 344 : 164, height: 164)
            .background(Paper(appearance: entry.options.appearance)).environment(\.colorScheme, scheme)
        return NSBitmapImageRep(cgImage: ImageRenderer(content: face).cgImage!)
    }

    @MainActor private static func streetPixels(_ bitmap: NSBitmapImageRep, stopAfter: Int = .max) -> Int {
        var count = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                   color.greenComponent > 0.65, color.redComponent < 0.35, color.blueComponent < 0.35 {
                    count += 1
                    if count > stopAfter { return count }
                }
            }
        }
        return count
    }

    @MainActor private static func everyEdit(_ provider: Provider, now: Date) {
        var checks = 0
        for medium in [false, true] {
            for scheme in [ColorScheme.light, .dark] {
                var rendered = [Set<Data>(), Set<Data>()]
                for units in RunUnits.allCases {
                    for recovery in RecoveryMetric.allCases {
                        for color in RouteColor.allCases {
                            for style in RunAppearance.looks {
                                let intent = GarminDisplayIntent()
                                intent.units = units
                                intent.appearance = style
                                intent.recovery = recovery
                                intent.routeColor = color
                                for showLabels in [true, false] {
                                    intent.showLabels = showLabels
                                    let timeline = provider.timeline(now: now, options: intent.options)
                                    precondition(timeline.entries.count >= 2)
                                    for (index, entry) in timeline.entries.prefix(2).enumerated() {
                                        precondition(entry.options.showLabels == showLabels)
                                        autoreleasepool {
                                            let image = raster(entry.snapshot!, medium: medium, entry: entry, scheme: scheme)
                                            precondition(streetPixels(image, stopAfter: 200) > 200)
                                            let data = image.representation(using: .png, properties: [:])!
                                            precondition(rendered[index].insert(data).inserted, "An edit produced an identical face")
                                        }
                                        checks += 1
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        precondition(checks == 1440)
        print("PASS 1440 distinct-setting checks across 180 edits, labels on and off, two sizes, light/dark, current and expired maps")
    }

    @MainActor private static func displayEdits(_ run: Snapshot) -> [WidgetOptions] {
        let original = GarminDisplayIntent()
        let defaults = original.options
        precondition(defaults == WidgetOptions())
        precondition(WidgetOptions().showLabels && original.showLabels && defaults.showLabels)
        precondition(defaults.units == .miles && defaults.recovery == .restingHeart && defaults.routeColor == .cyan)
        precondition(defaults.units.convert(miles: 1) == 1 && run.last?.pace(in: .miles) == "8:00")

        let intent = GarminDisplayIntent()
        intent.units = .kilometers
        intent.recovery = .hrv
        intent.routeColor = .mint
        intent.showLabels = false
        let hrv = intent.options
        precondition(hrv.units == .kilometers && hrv.recovery == .hrv && hrv.routeColor == .mint && !hrv.showLabels)
        precondition(abs(hrv.units.convert(miles: 1) - 1.609344) < 0.000001 && run.last?.pace(in: .kilometers) == "4:58")
        intent.recovery = .sleepScore
        intent.routeColor = .pink
        intent.showLabels = true
        let sleep = intent.options
        precondition(sleep.showLabels && !hrv.showLabels)
        precondition(sleep.units == .kilometers && sleep.recovery == .sleepScore && sleep.routeColor == .pink)
        precondition(original.options == defaults && GarminDisplayIntent().options == defaults)
        precondition(defaults.recovery.reading(run) == "49" && hrv.recovery.reading(run) == "72")
        precondition(sleep.recovery.reading(run) == "88")
        let missing = Snapshot.fixture(.missing)
        for options in [defaults, hrv, sleep] {
            let metrics = options.orderedRecovery
            precondition(metrics.count == 3 && metrics.first == options.recovery)
            precondition(metrics.contains(.restingHeart) && metrics.contains(.hrv) && metrics.contains(.sleepScore))
            precondition(options.recovery.reading(missing) == "—")
        }
        return [defaults, hrv, sleep]
    }

    @MainActor private static func streetRecovery(_ run: Snapshot, in dir: URL) async throws {
        precondition(!run.sample && run.routeIdentity != nil)
        let folder = dir.appending(path: "street-recovery")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(directory: folder)
        let png = streetPNG()
        let corrupt = Data([1, 2, 3])
        var incoming = run
        incoming.streetMap = png
        var changed = run
        changed.routeIdentity = Data([9, 9])
        changed.keepMapIfSameRun(as: incoming)
        precondition(changed.streetMap == nil)
        var damaged = run
        damaged.streetMap = corrupt
        var missing = run
        missing.track = nil
        missing.keepMapIfSameRun(as: damaged)
        precondition(missing.streetMap == nil && missing.track == nil)

        var reloads = 0
        var serverTimeout = false
        let mock = SyncServices(load: { UUID().uuidString }, save: { _ in fatalError("Unexpected credential save") },
                               remove: { fatalError("Unexpected credential removal") }, fetch: { _, streets, newConnection, _ in
            precondition(!newConnection)
            if serverTimeout { throw Failure.http(.login, 504) }
            if !streets { return run }
            return incoming
        }, clear: {}, reload: { reloads += 1 })
        var app = Session(store: store, services: mock)
        let configurations = displayEdits(run)
        let provider = Provider(store: store)
        for cycle in 0..<4 {
            if cycle == 1 {
                incoming.track = nil
                incoming.streetMap = nil
            }
            if cycle == 2 {
                app = Session(store: store, services: mock)
                incoming.track = [TrackPoint(0, 0), TrackPoint(1, 1)]
                incoming.streetMap = corrupt
            }
            if cycle == 3 {
                incoming = run
                incoming.streetMap = streetPNG(blank: true)
            }
            incoming.hrv = 70 + cycle
            let refreshed = await app.sync()
            precondition(refreshed && reloads == cycle + 1)
            let options = configurations[cycle % configurations.count]
            let timeline = provider.timeline(now: run.updated, options: options)
            let saved = timeline.entries[0].snapshot!
            precondition(saved.hrv == incoming.hrv && saved.streetMap == png)
            precondition(saved.track?.map(\.x) == run.track?.map(\.x) && saved.track?.map(\.y) == run.track?.map(\.y))
            precondition(timeline.entries.count == (saved.expires < saved.weekEnd ? 3 : 2))
            precondition(timeline.entries[1].date == saved.expires)
            let rollover = timeline.entries.last!
            precondition(rollover.date == saved.weekEnd && rollover.snapshot?.weeklyTotal(at: rollover.date) == nil)
            precondition(rollover.snapshot?.streetImage != nil && rollover.options == options)
            let stale = provider.timeline(now: saved.expires, options: options)
            precondition(stale.entries.count == (saved.expires < saved.weekEnd ? 2 : 1) && stale.entries[0].options == options)
            let independent = provider.timeline(now: run.updated)
            precondition(independent.entries.allSatisfy { $0.options == configurations[0] })
            var routeOnly = saved
            routeOnly.streetMap = nil
            for entry in timeline.entries {
                precondition(entry.options == options && entry.snapshot?.streetMap == png)
                for medium in [false, true] {
                    let control = streetPixels(raster(routeOnly, medium: medium, entry: entry, scheme: .light))
                    let pixels = streetPixels(raster(entry.snapshot!, medium: medium, entry: entry, scheme: .light))
                    precondition(pixels > control + 200, "Street image missing from rendered face")
                }
            }
        }
        everyEdit(provider, now: run.updated)
        serverTimeout = true
        let failed = await app.sync()
        precondition(!failed && reloads == 4 && app.connected)
        precondition(app.message.contains("HTTP 504") && !app.message.contains("Sign-in failed"))
        precondition(store.read()?.streetMap == png && app.value?.streetMap == png)
        serverTimeout = false
        let disabled = await app.sync(map: false)
        precondition(disabled && app.streets == false && reloads == 5)
        precondition(store.read()?.streetMap == nil && app.value?.streetMap == nil)
        print("PASS server timeout preserves saved streets and disabling streets removes the prior map")
        print("PASS synthetic street PNG, blank, corrupt and mismatched maps, relaunch, four syncs and both rendered sizes")
        print("PASS independent widget edits, miles and kilometers, recovery order, route colors and stale entries")
    }

    @MainActor static func grid(_ saved: Snapshot, _ name: String, _ now: Date, _ dir: URL,
                                options: WidgetOptions = WidgetOptions(), side: CGFloat = 155) throws {
            try render(VStack(spacing: 14) {
                ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
                    HStack(spacing: 14) {
                        ForEach([false,true], id: \.self) { medium in
                            Face(value: saved, now: now, medium: medium, options: options)
                                .frame(width: medium ? (side == 164 ? 344 : 329) : side, height: side)
                                .background(Paper(appearance: options.appearance)).clipShape(.rect(cornerRadius: 22))
                        }
                    }.environment(\.colorScheme, scheme)
                }
            }.padding(20).background(Color.gray.opacity(0.35)),name,dir)
    }
    @MainActor static func render(_ content: some View, _ name: String, _ dir: URL) throws {
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.cgImage else { fatalError("Empty render") }
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: dir.appending(path: name + ".png"))
    }
}

// All requests in this test terminate here, including unexpected paths.
final class FixtureProtocol: URLProtocol {
    static let archive = Data(base64Encoded: "UEsDBBQAAAAIAM66m13wREtlMQAAADUAAAALAAAAZml4dHVyZS5maXTjEUhhUGdgYNBz8wxxYGAQYWBiYGllZGllWNDGCMYMZ9oZGTq6gIyCPkaGmh4ggwEAUEsBAhQDFAAAAAgAzrqbXfBES2UxAAAANQAAAAsAAAAAAAAAAAAAAIABAAAAAGZpeHR1cmUuZml0UEsFBgAAAAABAAEAOQAAAFoAAAAAAA==")!
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        precondition(url.host == "personal.connectapi.garmin.com")
        let data: Data
        let date = Snapshot.dates(.now).last!
        switch url.path {
        case "/personalapitoken-service/personal-api/personal-api-key/token":
            precondition(request.httpMethod == "POST")
            data = Data(#"{"access_token":"synthetic"}"#.utf8)
        case "/activitylist-service/activities/search/activities":
            precondition(url.query?.contains("activityType=running") == true)
            data = Data(#"[{"startTimeLocal":"\#(date) 00:00:00","distance":1609.344,"duration":480,"activityId":42}]"#.utf8)
        case "/download-service/files/activity/42": data = Self.archive
        case "/usersummary-service/usersummary/daily": data = Data(#"{"restingHeartRate":49}"#.utf8)
        case "/hrv-service/hrv/" + date: data = Data(#"{"hrvSummary":{"lastNightAvg":72}}"#.utf8)
        case "/sleep-service/sleep/dailySleep": data = Data(#"{"sleepScores":{"overall":{"value":88}}}"#.utf8)
        default: fatalError("Unexpected fixture path")
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
