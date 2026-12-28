import SwiftUI

extension Proof {
    @MainActor static func checkStyles(in dir: URL) throws {
        let path = dir.appending(path: "style-test")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let store = Store(directory: path)
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 4, day: 11, hour: 12))!
        let sample = Snapshot.fixture(now: day)
        try store.save(sample)
        let bytes = try Data(contentsOf: store.file!)
        var reloads = 0
        let service = SyncServices(fetch: { _,_,_ in fatalError("Styles may not fetch health data") },
                                   clear: {}, reload: { reloads += 1 })
        let session = Session(store: store, services: service)
        let provider = Provider(store: store)
        let edit = GarminDisplayIntent()
        precondition(session.appearance == .track && edit.appearance == .useApp)
        for style in [RunAppearance.paper, .graphite, .sunset, .track] {
            session.changeAppearance(style)
            let reopened = Session(store: store, services: service)
            precondition(reopened.appearance == style)
            let match = provider.timeline(now: day, options: edit.rawOptions)
            precondition(match.entries.allSatisfy { $0.options.appearance == style })
            let pinned = GarminDisplayIntent()
            pinned.appearance = .graphite
            let override = provider.timeline(now: day, options: pinned.rawOptions)
            precondition(override.entries.allSatisfy { $0.options.appearance == .graphite })
        }
        let unchanged = try Data(contentsOf: store.file!)
        precondition(unchanged == bytes && reloads == 4 && session.appearanceError == nil)
        let bad = Session(store: Store(directory: nil), services: service)
        bad.changeAppearance(.paper)
        precondition(bad.appearance == .track && bad.appearanceError != nil)
        print("PASS four app styles, per-widget overrides, relaunch, no data fetch or changes, safe storage failure")
        try render(VStack(alignment: .leading, spacing: 22) {
            ForEach(RunAppearance.looks, id: \.self) { look in
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(look.title).font(.system(size: 22, weight: .semibold, design: look.typeface))
                        Text(look == .track ? "Adaptive" : look == .paper ? "Warm white" : look == .graphite ? "Monochrome" : "Dusk gradient")
                            .font(.system(size: 13, weight: .regular)).foregroundStyle(.secondary)
                    }.frame(width: 123, alignment: .leading)
                    ForEach([false, true], id: \.self) { medium in
                        Face(value: sample, now: day, medium: medium, options: WidgetOptions(appearance: look))
                            .frame(width: medium ? 344 : 164, height: 164)
                            .background(Paper(appearance: look))
                            .clipShape(.rect(cornerRadius: 22))
                            .shadow(color: .black.opacity(0.09), radius: 6, y: 3)
                            .environment(\.colorScheme, .dark)
                    }
                }
            }
        }.padding(28).background(Color(red: 0.915, green: 0.926, blue: 0.94))
            .environment(\.colorScheme, .light), "Styles", dir)
    }
}
