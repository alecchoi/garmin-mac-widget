import SwiftUI
import ServiceManagement
import WidgetKit
import OSLog

#if !PROOF
// The scheduler belongs to the app, so closing the preview window doesn't stop it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let session = Session(store: Store(), preferences: .standard)
    static let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = Self.icon { NSApp.applicationIconImage = icon }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(checkForUpdates), name: NSWorkspace.didWakeNotification, object: nil)
        session.prepareFirstLaunch()
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let build, UserDefaults.standard.string(forKey: "displayBuild") != build {
            // Re-render the existing local snapshot after a layout update.
            WidgetCenter.shared.reloadTimelines(ofKind: Store.kind)
            UserDefaults.standard.set(build, forKey: "displayBuild")
        }
        checkForUpdates()
    }

    @objc private func checkForUpdates() {
        Task { await session.checkDue() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct GarminApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window(Store.displayName, id: "home") { Home(session: delegate.session) }
            .windowResizability(.contentSize)
            .commands {
                CommandGroup(replacing: .appInfo) {
                    Button("About Garmin Mac Widget") {
                        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
                        if let icon = AppDelegate.icon { options[.applicationIcon] = icon }
                        NSApp.orderFrontStandardAboutPanel(options: options)
                    }
                }
            }
        MenuBarExtra("Garmin Mac Widget", image: "TrackMenu") {
            RunMenu(session: delegate.session)
        }
    }
}

struct RunMenu: View {
    @Environment(\.openWindow) private var openWindow
    let session: Session
    var body: some View {
        Text(session.status)
        Button("Open Garmin Mac Widget") {
            openWindow(id: "home")
            NSApp.activate(ignoringOtherApps: true)
        }
        if session.connected {
            Button("Refresh now") { Task { await session.sync() } }
                .disabled(session.busy)
            Toggle("Refresh every 30 minutes", isOn: session.autoBinding)
                .disabled(session.busy)
        }
        Divider()
        Button("Quit Garmin Mac Widget") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
#endif

// The first choice goes straight to WidgetKit. For a burst, send the final
// saved choice once instead of queuing every intermediate style for display.
@MainActor
final class EditReload {
    private let send: () -> Void
    private var pending: Task<Void, Never>?
    private var last: ContinuousClock.Instant?

    init(send: @escaping () -> Void) { self.send = send }

    func request() {
        pending?.cancel()
        let now = ContinuousClock.now
        if let last, now - last < .milliseconds(300) {
            pending = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard !Task.isCancelled else { return }
                self?.fire()
            }
        } else { fire() }
    }

    private func fire() {
        last = .now
        send()
    }
}

struct SyncServices {
    var now: () -> Date = { .now }
    var load: () throws -> String = Vault.load
    var save: (String) throws -> Void = Vault.save
    var remove: () throws -> Void = Vault.remove
    var fetch: (String, Bool, Bool, Bool) async throws -> Snapshot
    var clear: () async -> Void
    var reload: () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: Store.kind) }
    var editReload: (@MainActor () -> Void)?

    @MainActor static func installed() -> Self {
        let client = GarminClient()
        let edits = EditReload {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? Store.kind, category: "Timeline")
                .info("Request appearance reload")
            // This app has one widget kind. Refresh every installed size together.
            WidgetCenter.shared.reloadAllTimelines()
        }
        return Self(fetch: { try await client.fetch(key: $0, streets: $1, forceNew: $2, latestActivity: $3) },
                    clear: { await client.clear() }, editReload: { edits.request() })
    }
}

@MainActor
@Observable
final class Session {
    static let interval: TimeInterval = 30 * 60
    var mode = Snapshot.Example.complete
    private(set) var layout = WidgetLayout()
    private(set) var appearanceError: String?
    private(set) var value: Snapshot?
    private(set) var busy = false
    private(set) var automatic = false
    private(set) var disconnectPending = false
    private(set) var streets = true
    private(set) var next: Date?
    static let sampleMessage = "Sample data only. Connect Garmin to see your runs."
    static let savedMessage = "Last saved Garmin summary."
    private(set) var message = Session.sampleMessage
    private var retryAfter: Date?
    private var failures = 0
    private let store: Store
    private let services: SyncServices
    private let preferences: UserDefaults?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    private static let retryDisconnect = "Disconnect incomplete. Open Connect Garmin and choose Retry disconnect."

    var latestActivity: Bool { connected && value?.latestActivity == true }
    var connected: Bool { value?.sample == false }
    var status: String {
        if busy { return "Refreshing…" }
        guard connected else { return "Sample data" }
        guard automatic, let next else { return "Manual refresh" }
        return "Next refresh " + next.formatted(date: .omitted, time: .shortened)
    }
    var mapStatus: String {
        guard let value, let last = value.last else { return latestActivity ? "No recent activity" : "No recent run" }
        guard value.hasRoute else { return last.isTreadmill ? "Treadmill · Indoor" : last.title + " · No GPS route" }
        if !streets { return "Route only" }
        guard value.streetImage != nil else { return "Streets pending" }
        return "Street map"
    }

    var autoBinding: Binding<Bool> {
        Binding(get: { self.automatic }, set: { self.setAutomatic($0) })
    }

    init(store: Store, preferences: UserDefaults? = nil, services: SyncServices? = nil) {
        let services = services ?? .installed()
        self.store = store
        self.preferences = preferences
        self.services = services
        layout = store.layout
        retryAfter = preferences?.object(forKey: "retryAfter") as? Date
        // A pending cleanup must never reactivate a previous user's connection.
        // No Keychain calls are made on launch to check whether a key exists.
        if preferences?.bool(forKey: "disconnectPending") == true {
            disconnectPending = true
            value = .fixture()
            message = Self.retryDisconnect
            return
        }
        value = store.read() ?? .fixture()
        if let value, value.sample {
            if value.last == nil { mode = .missing }
            else if value.expires <= services.now() { mode = .stale }
            else if value.last?.isTreadmill == true { mode = .treadmill }
            else if value.last?.isRide == true { mode = .ride }
            else if value.last?.sport == "strength_training" { mode = .strength }
            else if !value.hasRoute { mode = .noGPS }
        } else if let value {
            automatic = preferences?.bool(forKey: "autoEnabled") == true
            streets = preferences?.object(forKey: "includeStreets") as? Bool ?? true
            if automatic {
                next = max(value.updated.addingTimeInterval(Self.interval),
                           preferences?.object(forKey: "nextSync") as? Date ?? .distantPast,
                           retryAfter ?? .distantPast)
            }
            message = Self.savedMessage
        }
    }

    func prepareFirstLaunch() {
        // The gallery can ask for a timeline before anyone clicks Refresh sample.
        // Create once, without replacing an existing or temporarily unreadable summary.
        guard !disconnectPending, let value, value.sample else { return }
        do {
            guard let url = store.file else { throw CocoaError(.fileWriteNoPermission) }
            guard !FileManager.default.fileExists(atPath: url.path) else { return }
            try store.save(value, createOnly: true)
        } catch {
            message = "Couldn’t share the sample with your widgets. Check the app installation and try Refresh sample."
        }
    }

    func editWidgets(_ updated: WidgetLayout) {
        guard updated != layout else { return }
        do {
            try store.setLayout(updated)
            layout = updated
            appearanceError = nil
            if let reload = services.editReload { reload() } else { services.reload() }
        } catch {
            appearanceError = "Couldn’t save these edits. Check the app’s shared storage."
        }
    }

    private func schedule(_ date: Date?) {
        scheduled?.cancel()
        scheduled = nil
        next = automatic && connected ? date : nil
        preferences?.set(next, forKey: "nextSync")
        guard let next else { return }
        let delay = max(0, next.timeIntervalSince(services.now()))
        scheduled = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay), tolerance: .seconds(min(10, delay / 10))) }
            catch { return }
            guard !Task.isCancelled else { return }
            await self?.checkDue()
        }
    }

    func checkDue() async {
        guard automatic, connected, !busy, let next else { return }
        if services.now() >= next { await sync() }
        else { schedule(next) }
    }

    func setAutomatic(_ enabled: Bool) {
        guard !busy, connected else { return }
        automatic = enabled
        preferences?.set(enabled, forKey: "autoEnabled")
        let target = max(value?.updated.addingTimeInterval(Self.interval) ?? .distantPast,
                         retryAfter ?? .distantPast, services.now())
        schedule(enabled ? target : nil)
        message = enabled ? "Refreshes every 30 minutes while the app runs." : "Automatic refresh is off."
    }

    func showSample(_ example: Snapshot.Example) {
        guard !busy, !connected else { return }
        mode = example
        value = .fixture(example)
    }

    @discardableResult
    func publish(_ snapshot: Snapshot, reload: (() -> Void)? = nil) -> Bool {
        commit(snapshot, newKey: nil, reload: reload)
    }

    private func commit(_ snapshot: Snapshot, newKey: String?, reload: (() -> Void)? = nil) -> Bool {
        // A missing App Group or failed write must not install or replace a key.
        // Notify WidgetKit only after both stores succeed.
        let previous = newKey == nil ? nil : store.read()
        do {
            try store.save(snapshot)
        } catch {
            message = "Couldn’t save. Check that the app can write its shared summary."
            if newKey != nil { message += " The new key wasn’t saved." }
            return false
        }
        if let newKey {
            do {
                try services.save(newKey)
            } catch {
                do {
                    try store.save(previous ?? .fixture())
                    message = "Keychain couldn’t save the new key. The previous widget data was restored. Automatic refresh is off."
                } catch {
                    // A second storage failure makes the on-disk identity uncertain.
                    // Keep sync off and make the same removal control available after launch.
                    disconnectPending = true
                    preferences?.set(true, forKey: "disconnectPending")
                    value = .fixture()
                    message = "Keychain couldn’t save the new key. Widget data may remain visible. " + Self.retryDisconnect
                }
                return false
            }
        }
        value = snapshot
        (reload ?? services.reload)()
        message = snapshot.sample ? "Sample saved. Widget refresh requested." : "Garmin summary updated."
        return true
    }

    @discardableResult
    func sync(key: String? = nil, enable: Bool? = nil, map: Bool? = nil, allSports: Bool? = nil) async -> Bool {
        guard !busy else { return false }
        guard !disconnectPending || key != nil else {
            message = Self.retryDisconnect
            return false
        }
        if let retryAfter, retryAfter > services.now() {
            message = "Garmin requested a pause until " + retryAfter.formatted(date: .abbreviated, time: .shortened)
            return false
        }
        busy = true
        defer { busy = false }
        message = "Refreshing…"
        let includeStreets = map ?? streets
        do {
            let credential = try key ?? services.load()
            var fresh = try await services.fetch(credential, includeStreets, key != nil, allSports ?? latestActivity)
            if key == nil && includeStreets { fresh.keepMapIfSameRun(as: value) }
            guard !fresh.sample else { throw Failure.response }
            guard commit(fresh, newKey: key) else {
                automatic = false
                preferences?.set(false, forKey: "autoEnabled")
                schedule(nil)
                await services.clear()
                return false
            }
            disconnectPending = false
            preferences?.removeObject(forKey: "disconnectPending")
            failures = 0
            retryAfter = nil
            preferences?.removeObject(forKey: "retryAfter")
            streets = includeStreets
            preferences?.set(streets, forKey: "includeStreets")
            automatic = enable ?? automatic
            preferences?.set(automatic, forKey: "autoEnabled")
            schedule(services.now().addingTimeInterval(Self.interval))
            return true
        } catch {
            let failure = error as? Failure ?? .response
            message = failure.explanation
            switch failure {
            case .noKey, .unauthorized, .keychain, .permission, .invalidKey, .expiredToken:
                await services.clear()
                automatic = false
                preferences?.set(false, forKey: "autoEnabled")
                schedule(nil)
            case .rateLimited(let until):
                let resume = max(until, services.now().addingTimeInterval(Self.interval))
                retryAfter = resume
                preferences?.set(resume, forKey: "retryAfter")
                schedule(resume)
                message = "Garmin requested a pause until " + resume.formatted(date: .abbreviated, time: .shortened)
            default:
                failures = min(4, failures + 1)
                let delay = Self.interval * Double(1 << (failures - 1))
                schedule(services.now().addingTimeInterval(delay))
            }
            return false
        }
    }

    func disconnect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        disconnectPending = true
        preferences?.set(true, forKey: "disconnectPending")
        automatic = false
        streets = true
        retryAfter = nil
        failures = 0
        schedule(nil)
        for name in ["autoEnabled", "includeStreets", "retryAfter"] { preferences?.removeObject(forKey: name) }
        await services.clear()
        mode = .complete
        let sample = Snapshot.fixture()
        let saved = publish(sample)
        if !saved { value = sample }
        do {
            try services.remove()
            if saved {
                disconnectPending = false
                preferences?.removeObject(forKey: "disconnectPending")
                message = "Disconnected. Showing sample data."
            } else {
                message = "The key was removed, but widget data may remain visible. " + Self.retryDisconnect
            }
        } catch {
            message = (saved ? "Couldn’t remove the saved key. " : "The saved key and widget data may remain. ")
                + Self.retryDisconnect
        }
    }
}

struct Home: View {
    let session: Session
    @State private var setup = false
    @State private var installedSizes: [String]?
    @State private var smallOptions = WidgetOptions(appearance: .useApp)
    @State private var mediumOptions = WidgetOptions(appearance: .useApp)
    @State private var copies: [WidgetCopy] = []
    @State private var scope = EditScope.linked
    @State private var target = EditTarget.both
    @State private var previewStyle: RunAppearance?
    @State private var statusUnavailable = false
    @Environment(\.scenePhase) private var scenePhase
    init(session: Session) { self.session = session }
    init(store: Store) { self.init(session: Session(store: store)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.value?.latestActivity == true ? "Activity summary" : "Run summary").font(.system(size: 23, weight: .semibold))
                    if let value = session.value, !value.sample {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Text("Connected").fontWeight(.medium)
                            Text("·  Updated " + value.updated.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                        }.font(.callout)
                    } else {
                        Text("Sample data  ·  Connect Garmin to see your runs.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if session.connected {
                    Button("Garmin settings") { setup = true }
                } else {
                    Button("Connect Garmin") { setup = true }.buttonStyle(.borderedProminent)
                }
            }
            HStack(spacing: 20) {
                preview(false)
                preview(true)
            }
            LiveEditor(session: session, target: $target, previewStyle: $previewStyle, small: previewOptions(false),
                       medium: previewOptions(true), scope: $scope, copies: copies)
            Divider()
            if session.connected {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Toggle("Refresh every 30 minutes", isOn: session.autoBinding)
                            .toggleStyle(.switch).font(.body.weight(.medium))
                        Spacer()
                        Button("Refresh now") { Task { await session.sync() } }
                    }
                    HStack {
                        Label(session.mapStatus, systemImage: session.value?.hasRoute == true ? "map" : session.value?.last?.symbol ?? "figure.run")
                        Spacer()
                        Text(session.status)
                    }.foregroundStyle(.secondary).font(.callout)
                    if let notes = session.value?.availability, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(notes, id: \.self) { note in Text(note).fixedSize(horizontal: false, vertical: true) }
                        }.foregroundStyle(.secondary).font(.callout)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    Picker("Preview", selection: Binding(get: { session.mode }, set: { session.showSample($0) })) {
                        ForEach(Snapshot.Example.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }.pickerStyle(.menu).frame(width: 242)
                    Spacer()
                    Button("Refresh sample") { session.publish(.fixture(session.mode)) }
                }
            }
            if session.message != Session.sampleMessage && session.message != Session.savedMessage {
                Text(session.message).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                if statusUnavailable {
                    Text("Couldn’t check widget sizes. Try again.")
                } else if let installedSizes, !installedSizes.isEmpty {
                    Label("Active widgets  ·  " + installedSizes.joined(separator: "  ·  "), systemImage: "rectangle.grid.1x2")
                    Spacer()
                    Text("Click a widget to edit its size here.")
                } else {
                    Text(installedSizes == nil ? "Checking widgets…" : "Control-click the desktop → Edit Widgets → \(Store.displayName).")
                }
                Spacer()
                Button { checkWidgets() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).help("Check widget sizes").accessibilityLabel("Check widget sizes")
            }
            .foregroundStyle(.secondary).font(.callout)
        }.frame(width: 528).padding(26).fixedSize().disabled(session.busy)
        .task(id: scenePhase) { checkWidgets() }
        .onChange(of: session.value?.updated) { checkWidgets() }
        .onChange(of: target) {
            previewStyle = nil
            if case .custom(let id) = scope,
               let copy = copies.first(where: { $0.id == id }), target != copy.size {
                scope = .linked
            }
        }
        .sheet(isPresented: $setup) { Setup(session: session) }
        .onOpenURL { url in
            guard url.scheme == Store.scheme, url.host == "summary" else { return }
            NSApp.activate()
            target = EditTarget(rawValue: url.lastPathComponent) ?? .both
            let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "copy" }?.value
            scope = .linked
            checkWidgets(opening: id)
        }
    }

    private func checkWidgets(opening copyID: String? = nil) {
        WidgetCenter.shared.getCurrentConfigurations { result in
            let infos = try? result.get()
            let ours = infos?.filter { $0.kind == Store.kind } ?? []
            let families = ours.map(\.family)
            let names = [(WidgetFamily.systemSmall, "Small"), (.systemMedium, "Medium")]
                .compactMap { families.contains($0.0) ? $0.1 : nil }
            // Seed the live editor from the first copy of each size following the app.
            // A separately customized placement keeps its own WidgetKit intent.
            func options(_ family: WidgetFamily) -> WidgetOptions {
                let native = ours.filter { $0.family == family }.compactMap {
                    $0.widgetConfigurationIntent(of: GarminDisplayIntent.self)
                }
                return native.first { !$0.separate }?.rawOptions ?? WidgetOptions(appearance: .useApp)
            }
            let small = options(.systemSmall), medium = options(.systemMedium)
            let overrides = ours.compactMap { info -> WidgetCopy? in
                guard let intent = info.widgetConfigurationIntent(of: GarminDisplayIntent.self),
                      intent.separate else { return nil }
                return WidgetCopy(medium: info.family == .systemMedium, native: intent.rawOptions)
            }
            Task { @MainActor in
                statusUnavailable = infos == nil
                guard infos != nil else { return }
                installedSizes = names
                smallOptions = small
                mediumOptions = medium
                copies = Array(Set(overrides)).sorted { $0.id < $1.id }
                if let copyID, copies.contains(where: { $0.id == copyID && $0.size == target }) {
                    scope = .custom(copyID)
                } else if case .custom(let id) = scope, !copies.contains(where: { $0.id == id }) {
                    scope = .linked
                }
            }
        }
    }

    private func previewOptions(_ medium: Bool) -> WidgetOptions {
        if case .custom(let id) = scope,
           let copy = copies.first(where: { $0.id == id && $0.medium == medium }) {
            return session.layout.resolved(copy.native, medium: medium, separate: true)
        }
        return session.layout.resolved(medium ? mediumOptions : smallOptions, medium: medium)
    }

    private func preview(_ medium: Bool) -> some View {
        let options = previewOptions(medium)
        let size = medium ? EditTarget.medium : .small
        let displayed = target.includes(size) ? previewStyle.map { options.previewing($0) } ?? options : options
        return Button { target = size } label: {
            StyledFace(value: session.value, now: .now, medium: medium, options: displayed)
                .frame(width: medium ? 344 : 164, height: 164)
                .background {
                    // The window is opaque. Give Clear a neutral surface to show its tint.
                    if displayed.appearance == .clear { Color.primary.opacity(0.09) }
                }
                .clipShape(.rect(cornerRadius: 22)).shadow(color: .black.opacity(0.09), radius: 6, y: 3)
                .overlay {
                    if target == size {
                        RoundedRectangle(cornerRadius: 25).inset(by: -3).strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(.plain)
        .help("Edit " + size.title)
        .accessibilityAddTraits(target == size ? [.isSelected] : [])
    }
}

enum EditTarget: String, CaseIterable {
    case both, small, medium
    var title: String { rawValue.capitalized }
    func includes(_ size: Self) -> Bool { self == .both || self == size }
}

enum EditScope: Hashable {
    case linked, all, custom(String)
}

extension WidgetCopy {
    var size: EditTarget { medium ? .medium : .small }
}

extension WidgetLayout {
    // Editing both sizes changes just one field. Preserve the other choices for each size.
    func editing<T>(_ target: EditTarget, _ key: WritableKeyPath<WidgetEdits, T?>, _ value: T,
                    scope: EditScope = .linked, copies: [WidgetCopy] = []) -> Self {
        var copy = self
        if scope != .linked {
            var edits = copyEdits ?? [:]
            for profile in copies where target.includes(profile.size) {
                guard scope == .all || scope == .custom(profile.id) else { continue }
                edits[profile.id, default: WidgetEdits()][keyPath: key] = value
            }
            if !edits.isEmpty { copy.copyEdits = edits }
            if scope != .all { return copy }
        }
        if target.includes(.small) {
            var edits = smallEdits ?? WidgetEdits()
            edits[keyPath: key] = value
            copy.smallEdits = edits
        }
        if target.includes(.medium) {
            var edits = mediumEdits ?? WidgetEdits()
            edits[keyPath: key] = value
            copy.mediumEdits = edits
        }
        return copy
    }
}

private struct LiveEditor: View {
    let session: Session
    @Binding var target: EditTarget
    @Binding var previewStyle: RunAppearance?
    let small: WidgetOptions
    let medium: WidgetOptions
    @Binding var scope: EditScope
    let copies: [WidgetCopy]
    @State private var showHelp = false
    @Environment(\.colorScheme) private var scheme

    private func value<T: Equatable>(_ key: KeyPath<WidgetOptions, T>) -> T? {
        if target == .both && small[keyPath: key] != medium[keyPath: key] { return nil }
        let value = (target == .medium ? medium : small)[keyPath: key]
        if scope == .all {
            for copy in copies where target.includes(copy.size) {
                let resolved = session.layout.resolved(copy.native, medium: copy.medium, separate: true)
                if resolved[keyPath: key] != value { return nil }
            }
        }
        return value
    }

    private func set<T>(_ key: WritableKeyPath<WidgetEdits, T?>, _ newValue: T) {
        let layout = session.layout.editing(target, key, newValue, scope: scope, copies: copies)
        session.editWidgets(layout)
    }

    private var clearSelected: Bool { value(\.appearance) == .clear }

    private var copyPicker: some View {
        HStack {
            Picker("Apply to", selection: $scope) {
                Text("Linked widgets").tag(EditScope.linked)
                Text("All copies").tag(EditScope.all)
                if target != .both {
                    ForEach(Array(copies.filter { $0.size == target }.enumerated()), id: \.element.id) { index, copy in
                        let current = session.layout.resolved(copy.native, medium: copy.medium, separate: true)
                        Text("Copy \(index + 1) · \(current.appearance.title)")
                            .tag(EditScope.custom(copy.id))
                    }
                }
            }.pickerStyle(.menu).frame(width: 263)
            Spacer()
            if case .custom(let id) = scope {
                Button("Use Mac settings") {
                    var layout = session.layout
                    layout.copyEdits?[id] = nil
                    session.editWidgets(layout)
                }.disabled(session.layout.copyEdits?[id] == nil)
            } else {
                Text(scope == .all ? "Includes separate widgets" : "Excludes separate widgets")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Edit").font(.headline)
                Picker("Edit size", selection: $target) {
                    ForEach(EditTarget.allCases, id: \.self) { size in
                        Text(size.title).tag(size)
                    }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 218)
                Spacer()
                Text(previewStyle == nil ? "Saves automatically" : "Preview · Click to apply")
                    .font(.callout).foregroundStyle(.secondary)
                Button { showHelp = true } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel("Widget appearance help")
                    .help("Appearance and desktop settings")
                    .popover(isPresented: $showHelp, arrowEdge: .bottom) { colorHelp }
            }
            if copies.contains(where: { target.includes($0.size) }) { copyPicker }
            HStack(spacing: 8) {
                ForEach(RunAppearance.looks, id: \.self) { style in
                    let selected = style == value(\.appearance)
                    Button {
                        previewStyle = nil
                        set(\.appearance, style)
                    } label: {
                        HStack(spacing: 5) {
                            Paper(appearance: style)
                                .background {
                                    if style == .clear {
                                        Image(systemName: "checkerboard.rectangle")
                                            .resizable().foregroundStyle(.primary.opacity(0.18))
                                    }
                                }
                                .frame(width: 21, height: 21)
                                .clipShape(.rect(cornerRadius: 6))
                                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.12)) }
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark").font(.caption.bold())
                                            .foregroundStyle(style.dark(scheme) ? .white : .black)
                                    }
                                }
                                .accessibilityHidden(true)
                            Text(style.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8).padding(.horizontal, 6).frame(maxWidth: .infinity)
                        .background(.background.opacity(0.55), in: .rect(cornerRadius: 11))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11).strokeBorder(
                                selected ? Color.accentColor : .primary.opacity(0.13), lineWidth: selected ? 2 : 1)
                        }.contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { previewStyle = selected ? nil : style }
                        else if previewStyle == style { previewStyle = nil }
                    }
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                    .accessibilityHint("Apply to the selected sizes")
                }
            }
            HStack(alignment: .top, spacing: 12) {
                choice("Distance", \.units, \.units, RunUnits.allCases) { $0.rawValue.capitalized }
                    .frame(width: 121)
                choice("First metric", \.recovery, \.recovery, RecoveryMetric.allCases) { $0.label }
                    .frame(width: 147)
                choice("Route", \.routeColor, \.routeColor, RouteColor.allCases) { $0.rawValue.capitalized }
                    .frame(width: 111)
                choice("Metric labels", \.showLabels, \.showLabels, [true, false]) { $0 ? "Show" : "Hide" }
            }
            Text("Please wait 10 seconds for changes to appear on your widgets.")
                .font(.callout).foregroundStyle(.secondary)
            if let warning = session.appearanceError {
                Text(warning).foregroundStyle(.red)
            }
        }
    }

    private func choice<T: Hashable>(_ title: String, _ key: KeyPath<WidgetOptions, T>,
                                     _ edit: WritableKeyPath<WidgetEdits, T?>,
                                     _ choices: [T], label: @escaping (T) -> String) -> some View {
        let selection = Binding<T?>(get: { value(key) }, set: { option in
            if let option { set(edit, option) }
        })
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Picker(title, selection: selection) {
                if selection.wrappedValue == nil {
                    Text("Mixed").tag(Optional<T>.none).disabled(true)
                }
                ForEach(choices, id: \.self) { item in
                    Text(label(item)).tag(Optional(item))
                }
            }.labelsHidden().pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var colorHelp: some View {
        VStack(alignment: .leading, spacing: 10) {
            if clearSelected {
                Text("Clear on your desktop").font(.headline)
                Text("Clear uses a translucent tint and simple type. The desktop controls how much shows through. Reduce Transparency can make the background solid.")
                if #available(macOS 26.0, *) {
                    Text("For native glass across all icons and widgets, choose System Settings → Appearance → Icon & widget style → Clear.")
                }
            } else {
                Text("Show full color on the desktop").font(.headline)
                Text("The previews show your choices in full color. macOS can dim widgets or replace their gradients with a tint.")
                if #available(macOS 26.0, *) {
                    Text("In System Settings → Desktop & Dock, set Dim widgets on desktop to Never. In Appearance, set Icon & widget style to Default.")
                } else {
                    Text("In System Settings → Desktop & Dock, set Widget style to Full-color.")
                }
            }
            Text("These system settings affect all desktop widgets. A preview changes immediately. macOS schedules the desktop update.")
        }
        .fixedSize(horizontal: false, vertical: true).frame(width: 300).padding(18)
    }
}

struct Setup: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var issue: String?
    @State private var automatic: Bool
    @State private var streets: Bool
    @State private var allSports: Bool
    @State private var atLogin = false
    @State private var loginNotice = ""
    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    init(session: Session) {
        self.session = session
        _automatic = State(initialValue: session.connected ? session.automatic : true)
        _streets = State(initialValue: session.streets)
        _allSports = State(initialValue: session.latestActivity)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Garmin Connect", systemImage: "lock.shield").font(.title2.bold())
            if session.disconnectPending {
                Label("Sync is off. Retry disconnect to remove any remaining saved key and widget data.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if session.connected {
                Label("Connected using the key saved on this Mac.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Leave the key field empty to keep using your saved connection.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Sign in on Garmin’s site, create a Personal API key, then paste it below. Your Mac saves it in Keychain after you connect.")
                    .foregroundStyle(.secondary)
            }
            Link(session.connected ? "Manage keys on Garmin Connect ↗" : "Sign in on Garmin Connect ↗",
                 destination: URL(string: "https://connect.garmin.com/app/settings/personalApiToken")!)
            SecureField(session.connected ? "New Personal API key (optional)" : "Personal API key", text: $key)
            if session.busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Checking Garmin and loading your summary…")
                }
            } else if let issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Picker("Show on all widgets", selection: $allSports) {
                Text("Latest run").tag(false)
                Text("Latest activity").tag(true)
            }.pickerStyle(.segmented)
            Text("Latest activity includes all sports. Weekly mileage counts runs from Monday.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Refresh every 30 minutes and when due after wake", isOn: $automatic)
            Text("Closing the window keeps the app in the menu bar. Quitting stops refresh. Your route and recovery appear on your desktop.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("Include streets from Apple Maps", isOn: $streets)
            Text("Sends the activity area to Apple for street maps. Workouts without GPS show stats instead.")
                .font(.callout).foregroundStyle(.secondary)
#if COMMUNITY
            Text("Community edition stores the summary and optional map in a private folder in Application Support. Other apps with access to your files can read it. Your key stays in Keychain.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
#endif
            Divider()
            Toggle("Open Garmin Mac Widget at login", isOn: Binding(
                get: { atLogin }, set: { enable in
                    do {
                        if enable { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                        readLoginStatus()
                    } catch { loginNotice = "Check Login Items in System Settings." }
                }))
            if !loginNotice.isEmpty { Text(loginNotice).font(.callout).foregroundStyle(.secondary) }
            Text("Please wait 10 seconds for changes to appear on your widgets.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                if session.connected || session.disconnectPending {
                    Button(session.disconnectPending ? "Retry disconnect" : "Disconnect", role: .destructive) {
                        key = ""
                        dismiss()
                        Task { await session.disconnect() }
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if !session.connected && !session.disconnectPending && trimmed.isEmpty {
                    Button("Use saved key") { connect(nil) }
                }
                Button(session.connected && trimmed.isEmpty ? "Save and refresh" : "Connect") {
                    if !session.connected && trimmed.isEmpty {
                        issue = session.disconnectPending ? "Retry disconnect or paste a new Personal API key."
                            : "Paste your Personal API key above or choose Use saved key."
                    } else {
                        connect(trimmed.isEmpty ? nil : trimmed)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .disabled(session.busy)
        .padding(24).frame(width: 470).fixedSize(horizontal: false, vertical: true)
        .interactiveDismissDisabled(session.busy)
        .onAppear { readLoginStatus() }
        .onDisappear { key = "" }
    }

    private func connect(_ supplied: String?) {
        issue = nil
        Task {
            if await session.sync(key: supplied, enable: automatic, map: streets, allSports: allSports) {
                key = ""
                dismiss()
            } else {
                // Leave the masked entry available only while this sheet stays open.
                issue = session.message
            }
        }
    }

    private func readLoginStatus() {
        let status = SMAppService.mainApp.status
        atLogin = status == .enabled || status == .requiresApproval
        loginNotice = status == .requiresApproval ? "Approve this app in System Settings → Login Items." : ""
    }
}
