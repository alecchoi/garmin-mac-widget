import SwiftUI
import WidgetKit

extension Proof {
    @MainActor static func checkStyles(in dir: URL) throws {
        let path = dir.appending(path: "style-test")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let store = Store(directory: path)
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 4, day: 11, hour: 12))!
        let sample = Snapshot.fixture(now: day)
        try checkFirstLaunch(in: dir)
        checkAppearancePixels(sample, at: day)
        try store.save(sample)
        let bytes = try Data(contentsOf: store.file!)
        var reloads = 0
        let service = SyncServices(fetch: { _,_,_ in fatalError("Styles may not fetch health data") },
                                   clear: {}, reload: { reloads += 1 })
        let session = Session(store: store, services: service)
        let provider = Provider(store: store)
        let edit = GarminDisplayIntent()
        precondition(session.appearance == .track && edit.appearance == .useApp)
        for style in [RunAppearance.paper, .graphite, .sunset, .clear, .track] {
            session.changeAppearance(style)
            let reopened = Session(store: store, services: service)
            precondition(reopened.appearance == style)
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
        let unchanged = try Data(contentsOf: store.file!)
        precondition(unchanged == bytes && reloads == 5 && session.appearanceError == nil)
        let bad = Session(store: Store(directory: nil), services: service)
        bad.changeAppearance(.paper)
        precondition(bad.appearance == .track && bad.appearanceError != nil)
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
                                    fetch: { _, _, _ in fatalError("Fetched on first launch") },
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
                    let face = Face(value: sample, now: date, medium: medium, options: WidgetOptions(appearance: style))
                        .frame(width: width, height: 164).environment(\.colorScheme, scheme)
                        .environment(\.widgetRenderingMode, .accented)
                    let bitmap = NSBitmapImageRep(cgImage: ImageRenderer(content: face).cgImage!)
                    tinted.insert(bitmap.representation(using: .png, properties: [:])!)
                }
                precondition(backgrounds.count == 5 && tinted.count == 5)
            }
        }
        print("PASS 16 visible gradients, 4 translucent Clear backgrounds and 20 distinct renders without backgrounds")
    }
}
