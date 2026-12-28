import SwiftUI
import WidgetKit

extension Proof {
    @MainActor static func checkEditBurst() async throws {
        var lastChoice = RunAppearance.track
        var sent = [RunAppearance]()
        let edits = EditReload { sent.append(lastChoice) }
        edits.request()
        precondition(sent == [.track])
        for choice in [RunAppearance.paper, .graphite, .sunset, .clear] {
            lastChoice = choice
            edits.request()
        }
        try await Task.sleep(for: .milliseconds(300))
        precondition(sent == [.track, .clear])
        print("PASS first edit sent immediately and burst ends with only latest selection")
    }

    @MainActor static func checkStyles(in dir: URL) throws {
        let path = dir.appending(path: "style-test")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let store = Store(directory: path)
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 4, day: 11, hour: 12))!
        let sample = Snapshot.fixture(now: day)
        try checkFirstLaunch(in: dir)
        checkAppearancePixels(sample, at: day)
        checkRouteAndCaptions(sample, at: day)
        try store.save(sample)
        let bytes = try Data(contentsOf: store.file!)
        var reloads = 0
        let service = SyncServices(fetch: { _,_,_,_ in fatalError("Styles may not fetch health data") },
                                   clear: {}, reload: { reloads += 1 })
        let session = Session(store: store, services: service)
        let provider = Provider(store: store)
        let edit = GarminDisplayIntent()
        precondition(session.layout.defaultStyle == .track && edit.appearance == .useApp && !edit.separate)
        for style in [RunAppearance.paper, .graphite, .sunset, .clear, .track] {
            session.editWidgets(WidgetLayout(defaultStyle: style))
            let reopened = Session(store: store, services: service)
            precondition(reopened.layout.defaultStyle == style)
            let match = provider.timeline(now: day, options: edit.rawOptions)
            precondition(match.entries.allSatisfy { $0.options.appearance == style })
            precondition(provider.timeline(now: day).entries.first?.options.appearance == style)
            let pinned = GarminDisplayIntent()
            pinned.appearance = .graphite
            pinned.units = .kilometers
            let override = provider.timeline(now: day, options: pinned.rawOptions)
            precondition(override.entries.allSatisfy { $0.options.appearance == .graphite })
            let preview = pinned.rawOptions.previewing(style)
            precondition(preview.appearance == style && preview.units == .kilometers)
        }
        let legacyFile = path.appending(path: "widget-style.txt")
        try Data(#"{"defaultStyle":"clear","medium":{"units":"miles","recovery":"restingHeart","routeColor":"cyan","appearance":"track","showLabels":true}}"#.utf8).write(to: legacyFile)
        precondition(store.layout.resolved(edit.rawOptions, medium: false).appearance == .clear)
        precondition(store.layout.resolved(edit.rawOptions, medium: true).appearance == .track)
        try Data("paper".utf8).write(to: legacyFile)
        let migrated = Session(store: store, services: service)
        precondition(migrated.layout.defaultStyle == .paper)
        let small = WidgetOptions(units: .kilometers, routeColor: .mint, appearance: .paper)
        let medium = WidgetOptions(recovery: .hrv, appearance: .graphite)
        let first = migrated.layout.editing(.medium, \.showLabels, false)
        migrated.editWidgets(first)
        precondition(first.smallEdits == nil && first.mediumEdits?.showLabels == false)
        precondition(provider.timeline(now: day, options: small).entries.first?.options == small)
        for original in [medium, WidgetOptions(units: .kilometers, routeColor: .pink, appearance: .sunset)] {
            var expected = original
            expected.showLabels = false
            let copy = provider.timeline(now: day, options: original, medium: true)
            precondition(copy.entries.allSatisfy { $0.options == expected })
        }
        print("PASS label-only edits preserve different units, order, route colors and styles on two Medium copies")
        let opened = Session(store: store, services: service)
        precondition(opened.layout == first)
        let second = opened.layout.editing(.both, \.appearance, .clear)
        opened.editWidgets(second)
        let current = provider.timeline(now: day, options: small, medium: false)
        precondition(current.entries.allSatisfy { $0.options == small.previewing(.clear) })
        let expiring = provider.timeline(now: day, options: medium, medium: true)
        precondition(expiring.entries.allSatisfy { $0.options.appearance == .clear && !$0.options.showLabels && $0.options.recovery == .hrv })
        let independent = provider.timeline(now: day, options: medium, medium: true, separate: true)
        precondition(independent.entries.allSatisfy { $0.options == medium })
        try checkIndependentCopies(in: dir, sample: sample, at: day)
        let third = second.editing(.small, \.routeColor, .pink)
        precondition(third.mediumEdits == second.mediumEdits && third.smallEdits?.routeColor == .pink)
        opened.editWidgets(third)
        opened.editWidgets(third)
        precondition(store.layout == third)
        print("PASS migration, automatic save, both-size field edits, independent native settings, relaunch and expiration")
        let unchanged = try Data(contentsOf: store.file!)
        precondition(unchanged == bytes && reloads == 8 && session.appearanceError == nil)
        let bad = Session(store: Store(directory: nil), services: service)
        bad.editWidgets(WidgetLayout(defaultStyle: .paper))
        precondition(bad.layout.defaultStyle == .track && bad.appearanceError != nil)
        print("PASS five app styles, per-widget overrides, relaunch, no data fetch or changes, safe storage failure")
        try render(VStack(alignment: .leading, spacing: 22) {
            ForEach(RunAppearance.looks, id: \.self) { look in
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(look.title).font(.system(size: 22, weight: .semibold, design: look.typeface))
                            .italic(look == .sunset)
                        Text(styleCaption(look))
                            .font(.system(size: 13, weight: .regular)).foregroundStyle(.secondary)
                    }.frame(width: 123, alignment: .leading)
                    HStack(spacing: 16) {
                        ForEach([false, true], id: \.self) { medium in
                            Face(value: sample, now: day, medium: medium, options: WidgetOptions(appearance: look))
                                .frame(width: medium ? 344 : 164, height: 164)
                                .background(Paper(appearance: look))
                                .clipShape(.rect(cornerRadius: 22))
                                .shadow(color: .black.opacity(0.09), radius: 6, y: 3)
                                .environment(\.colorScheme, .dark)
                        }
                    }.background {
                        if look == .clear {
                            // The simulated desktop extends behind and between the translucent widgets.
                            RoundedRectangle(cornerRadius: 30)
                                .fill(Color(red: 0.33, green: 0.41, blue: 0.49))
                                .padding(-8)
                        }
                    }
                }
            }
        }.padding(28).background(Color(red: 0.915, green: 0.926, blue: 0.94))
            .environment(\.colorScheme, .light), "Styles", dir)
    }

    private static func styleCaption(_ style: RunAppearance) -> String {
        switch style {
        case .track, .useApp: "Adaptive"
        case .paper: "Cream & sage"
        case .graphite: "Monochrome"
        case .sunset: "Dusk gradient"
        case .clear: "Translucent"
        }
    }

    @MainActor private static func checkFirstLaunch(in root: URL) throws {
        let dir = root.appending(path: "fresh-install")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = Store(directory: dir)
        let services = SyncServices(load: { fatalError("Read Keychain on first launch") },
                                    fetch: { _, _, _, _ in fatalError("Fetched on first launch") },
                                    clear: {}, reload: {})
        let app = Session(store: store, services: services)
        app.prepareFirstLaunch()
        let first = Provider(store: store).timeline(now: .now).entries.first?.snapshot
        precondition(first?.sample == true && first?.last != nil)
        let saved = Snapshot.build(now: .now, runs: [], daily: nil, sleep: nil, sample: false)
        try store.save(saved)
        app.prepareFirstLaunch()
        precondition(store.read()?.sample == false)
        let unreadable = Data("corrupt".utf8)
        try unreadable.write(to: store.file!)
        Session(store: store, services: services).prepareFirstLaunch()
        let result = try Data(contentsOf: store.file!)
        precondition(result == unreadable)
        print("PASS first launch shares only a labeled sample and preserves existing summaries")
    }

    @MainActor private static func checkIndependentCopies(in dir: URL, sample: Snapshot, at date: Date) throws {
        let path = dir.appending(path: "multi-copy")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let store = Store(directory: path)
        try store.save(sample)
        let provider = Provider(store: store)
        let separate = WidgetOptions(units: .miles, recovery: .hrv, routeColor: .mint, appearance: .sunset)
        let profile = WidgetCopy(medium: true, native: separate)
        let copies = [profile]
        let original = WidgetLayout(smallEdits: .init(appearance: .clear),
                                    mediumEdits: .init(units: .kilometers, recovery: .sleepScore, appearance: .track))
        let changed = original.editing(.both, \.routeColor, .pink, scope: .all, copies: copies)
                              .editing(.both, \.showLabels, false, scope: .all, copies: copies)
        try store.setLayout(changed)
        for size in [true, false] {
            let entries = provider.timeline(now: date, medium: size).entries
            precondition(entries.allSatisfy { !$0.options.showLabels && $0.options.routeColor == .pink &&
                $0.options.appearance == (size ? .track : .clear) && $0.copyID == nil })
        }
        let custom = provider.timeline(now: date, options: separate, medium: true, separate: true)
        precondition(custom.entries.allSatisfy { !$0.options.showLabels && $0.options.routeColor == .pink &&
            $0.options.appearance == .sunset && $0.options.recovery == .hrv && $0.options.units == .miles &&
            $0.link(medium: true)?.query == "copy=" + profile.id })
        let reset = changed.editing(.medium, \.showLabels, true, scope: .custom(profile.id), copies: copies)
        precondition(reset.resolved(separate, medium: true, separate: true).showLabels)
        precondition(!reset.resolved(.init(), medium: true).showLabels)
        let different = separate.previewing(.paper)
        precondition(reset.resolved(different, medium: true, separate: true) == different)
        print("PASS all copies receive Pink and Hide while retaining their independent styles, units, links and order")
    }

    @MainActor private static func checkRouteAndCaptions(_ sample: Snapshot, at date: Date) {
        for mode in [WidgetRenderingMode.fullColor, .accented] {
            checkRouteAndCaptions(sample, at: date, mode: mode)
        }
        print("PASS full-color and accented Clear route colors and caption removal in both widget sizes")
    }

    @MainActor private static func checkRouteAndCaptions(_ sample: Snapshot, at date: Date, mode: WidgetRenderingMode) {
        for medium in [false, true] {
            let width = medium ? 344 : 164
            for color in [RouteColor.cyan, .pink, .mint] {
                var captions = [NSBitmapImageRep]()
                for show in [true, false] {
                    let options = WidgetOptions(routeColor: color, appearance: .clear, showLabels: show)
                    let face = StyledFace(value: sample, now: date, medium: medium, options: options)
                        .frame(width: CGFloat(width), height: 164).environment(\.colorScheme, .dark)
                        .environment(\.widgetRenderingMode, mode)
                    let image = NSBitmapImageRep(cgImage: ImageRenderer(content: face).cgImage!)
                    captions.append(image)
                    // Count the actual line color inside the map, away from the metric icons.
                    var matching = 0
                    for y in (medium ? 16 : 58)..<108 {
                        for x in (medium ? 166 : 12)..<(width - 16) {
                            let pixel = image.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                            // Allow for color profile differences while distinguishing the three hues.
                            let (r, g, b) = (pixel.redComponent, pixel.greenComponent, pixel.blueComponent)
                            let correct: Bool = switch color {
                            case .cyan: r < 0.5 && g > 0.8 && b > 0.9
                            case .pink: r > 0.85 && g < 0.65 && b > 0.65
                            case .mint: r < 0.5 && g > 0.85 && b < 0.8
                            }
                            if correct { matching += 1 }
                        }
                    }
                    precondition(matching > 100, "Missing \(color) route at \(width), labels \(show)")
                }
                // Small replaces the week caption with bars. Medium removes the caption row.
                var removed = 0
                for y in (medium ? 140..<153 : 114..<132) {
                    for x in (medium ? 16..<328 : 42..<72) {
                        let before = captions[0].colorAt(x: x, y: y)!.alphaComponent
                        let after = captions[1].colorAt(x: x, y: y)!.alphaComponent
                        if before - after > 0.15 { removed += 1 }
                    }
                }
                precondition(removed > (medium ? 100 : 15), "Caption pixels persisted at \(width)")
            }
        }
    }

    @MainActor private static func checkAppearancePixels(_ sample: Snapshot, at date: Date) {
        for medium in [false, true] {
            for scheme in [ColorScheme.light, .dark] {
                let width: CGFloat = medium ? 344 : 164
                var backgrounds = Set<Data>()
                var tinted = Set<Data>()
                for style in RunAppearance.looks {
                    let paper = Paper(appearance: style).frame(width: width, height: 164)
                        .environment(\.colorScheme, scheme)
                    let image = NSBitmapImageRep(cgImage: ImageRenderer(content: paper).cgImage!)
                    let a = image.colorAt(x: 8, y: 8)!.usingColorSpace(.sRGB)!
                    let b = image.colorAt(x: Int(width) - 9, y: 155)!.usingColorSpace(.sRGB)!
                    let combined = StyledFace(value: sample, now: date, medium: medium, options: .init(appearance: style))
                        .frame(width: width, height: 164).environment(\.colorScheme, scheme)
                    let rendered = NSBitmapImageRep(cgImage: ImageRenderer(content: combined).cgImage!)
                    for (x, y, expected) in [(8, 8, a), (Int(width) - 9, 155, b)] {
                        let actual = rendered.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                        precondition(abs(expected.redComponent - actual.redComponent) < 0.02 &&
                                     abs(expected.greenComponent - actual.greenComponent) < 0.02 &&
                                     abs(expected.blueComponent - actual.blueComponent) < 0.02 &&
                                     abs(expected.alphaComponent - actual.alphaComponent) < 0.02,
                                     "Wrong background for \(style) at \(width) in \(scheme)")
                    }
                    let delta = abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
                        + abs(a.blueComponent - b.blueComponent)
                    if style == .clear {
                        // Compare alpha at opposite corners and the center, allowing 8-bit rounding.
                        let center = image.colorAt(x: Int(width / 2), y: 82)!.usingColorSpace(.sRGB)!
                        for pixel in [a, center, b] {
                            precondition(pixel.alphaComponent > 0 && pixel.alphaComponent <= 115.0 / 255,
                                         "Clear must let the desktop show through")
                            precondition(abs(pixel.alphaComponent - a.alphaComponent) < 0.005)
                        }
                        precondition(delta < 0.015, "Clear should have no gradient")
                    } else {
                        precondition(delta > 0.18, "Background appears flat: \(style)")
                    }
                    backgrounds.insert(image.representation(using: .png, properties: [:])!)
                    // Without a gradient, typography and map geometry must still distinguish styles.
                    let face = combined.environment(\.widgetRenderingMode, .accented)
                    let bitmap = NSBitmapImageRep(cgImage: ImageRenderer(content: face).cgImage!)
                    precondition(bitmap.colorAt(x: 8, y: 8)!.alphaComponent == 0)
                    tinted.insert(bitmap.representation(using: .png, properties: [:])!)
                }
                precondition(backgrounds.count == 5 && tinted.count == 5)
            }
        }
        print("PASS 16 visible gradients, 4 translucent Clear backgrounds and 20 distinct renders without backgrounds")
    }
}
