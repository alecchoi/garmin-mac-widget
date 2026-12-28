import Foundation
import Darwin

extension Proof {
    @MainActor static func checkCommunity(in root: URL) throws {
        let folder = root.appending(path: "community", directoryHint: .isDirectory)
        precondition(CommunityFiles.prepare(folder, create: true))
        let host = Store(directory: folder, privateFiles: true)
        let widget = Store(directory: folder, privateFiles: true)
        let services = SyncServices(load: { fatalError("Unexpected Keychain access") },
                                    fetch: { _, _, _, _ in fatalError("Unexpected fetch") }, clear: {}, reload: {})
        let app = Session(store: host, services: services)
        app.prepareFirstLaunch()
        let sample = widget.read()!
        precondition(sample.sample)
        let provider = Provider(store: widget)
        for style in RunAppearance.looks {
            app.editWidgets(WidgetLayout(defaultStyle: style))
            precondition(widget.read()?.updated == sample.updated && widget.layout.defaultStyle == style)
            precondition(provider.timeline(now: .now).entries.first?.options.appearance == style)
        }
        let liveShape = Snapshot.build(now: .now, runs: [], daily: nil, sleep: nil, sample: false, hrv: 64)
        for style in [RunAppearance.sunset, .clear] {
            app.editWidgets(WidgetLayout(defaultStyle: style))
            precondition(app.publish(liveShape))
            let entry = provider.timeline(now: .now).entries[0]
            precondition(entry.snapshot?.hrv == 64 && entry.options.appearance == style)
        }
        let choices = WidgetLayout(smallEdits: WidgetEdits(appearance: .paper, showLabels: false),
                                   mediumEdits: WidgetEdits(units: .kilometers, routeColor: .mint, appearance: .clear))
        app.editWidgets(choices)
        precondition(app.publish(liveShape))
        precondition(widget.layout == choices)
        precondition(provider.timeline(now: .now, medium: true).entries.first?.options == WidgetOptions(units: .kilometers, routeColor: .mint, appearance: .clear))
        precondition(provider.timeline(now: .now, medium: false).entries.first?.options == WidgetOptions(appearance: .paper, showLabels: false))
        let file = host.file!
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        precondition(files == [file.lastPathComponent])
        var info = stat()
        precondition(lstat(file.path, &info) == 0 && info.st_mode & 0o777 == 0o600)
        precondition((try? host.save(sample, createOnly: true)) == nil && widget.read()?.hrv == 64)
        let link = root.appending(path: "other-location")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        precondition(!CommunityFiles.prepare(link, create: false))
        let alias = folder.appending(path: "alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
        precondition((try? CommunityFiles.read(alias)) == nil)
        print("PASS Community first launch, style and timeline after refresh, 0700/0600 storage and symlink rejection")
    }
}
