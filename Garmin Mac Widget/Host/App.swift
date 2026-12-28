import SwiftUI
import ServiceManagement
import WidgetKit

#if !PROOF
// The scheduler belongs to the app, so closing the preview window doesn't stop it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let session = Session(store: Store(), preferences: .standard)
    static let icon = Bundle.main.url(forResource: "Track", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) } ?? TrackBadge.artwork

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = Self.icon { NSApp.applicationIconImage = icon }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(checkForUpdates), name: NSWorkspace.didWakeNotification, object: nil)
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
        Window("Garmin Mac Widget", id: "home") { Home(session: delegate.session) }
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

struct SyncServices {
    var now: () -> Date = { .now }
    var load: () throws -> String = Vault.load
    var save: (String) throws -> Void = Vault.save
    var remove: () throws -> Void = Vault.remove
    var fetch: (String, Bool, Bool) async throws -> Snapshot
    var clear: () async -> Void
    var reload: () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: Store.kind) }

    static func installed() -> Self {
        let client = GarminClient()
        return Self(fetch: { try await client.fetch(key: $0, streets: $1, forceNew: $2) },
                    clear: { await client.clear() })
    }
}

@MainActor
@Observable
final class Session {
    static let interval: TimeInterval = 30 * 60
    var mode = Snapshot.Example.complete
    private(set) var appearance: RunAppearance = .track
    private(set) var appearanceError: String?
    private(set) var value: Snapshot?
    private(set) var busy = false
    private(set) var automatic = false
    private(set) var disconnectPending = false
    private(set) var streets = true
    private(set) var next: Date?
    private(set) var message = "Sample data only. Connect Garmin to see your runs."
    private var retryAfter: Date?
    private var failures = 0
    private let store: Store
    private let services: SyncServices
    private let preferences: UserDefaults?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    private static let retryDisconnect = "Disconnect incomplete. Open Connect Garmin and choose Retry disconnect."

    var connected: Bool { value?.sample == false }
    var status: String {
        if busy { return "Refreshing…" }
        guard connected else { return "Sample data" }
        guard automatic, let next else { return "Manual refresh" }
        return "Next refresh " + next.formatted(date: .omitted, time: .shortened)
    }
    var mapStatus: String {
        guard let value, value.last != nil else { return "No recent run" }
        guard (value.track?.count ?? 0) > 1 else { return "GPS route unavailable" }
        if !streets { return "Route only" }
        guard value.streetImage != nil else { return "Streets pending" }
        return "Street map"
    }

    var autoBinding: Binding<Bool> {
        Binding(get: { self.automatic }, set: { self.setAutomatic($0) })
    }

    init(store: Store, preferences: UserDefaults? = nil, services: SyncServices = .installed()) {
        self.store = store
        self.preferences = preferences
        self.services = services
        appearance = store.appearance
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
            mode = value.last == nil ? .missing : value.expires <= services.now() ? .stale : .complete
        } else if let value {
            automatic = preferences?.bool(forKey: "autoEnabled") == true
            streets = preferences?.object(forKey: "includeStreets") as? Bool ?? true
            if automatic {
                next = max(value.updated.addingTimeInterval(Self.interval),
                           preferences?.object(forKey: "nextSync") as? Date ?? .distantPast,
                           retryAfter ?? .distantPast)
            }
            message = "Last saved Garmin summary."
        }
    }

    func changeAppearance(_ look: RunAppearance) {
        guard look != .useApp, look != appearance else { return }
        do {
            try store.setAppearance(look)
            appearance = look
            appearanceError = nil
            services.reload()
        } catch {
            appearanceError = "Couldn’t save the widget style. Check the shared app group."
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
            message = "Couldn’t save. Check App Group signing for both targets."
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
    func sync(key: String? = nil, enable: Bool? = nil, map: Bool? = nil) async -> Bool {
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
            var fresh = try await services.fetch(credential, includeStreets, key != nil)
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
    @State private var statusUnavailable = false
    @Environment(\.scenePhase) private var scenePhase
    init(session: Session) { self.session = session }
    init(store: Store) { self.init(session: Session(store: store)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(session.connected ? "Garmin summary" : "Run summary").font(.title.bold())
                Spacer()
                if session.connected {
                    Label("Connected", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                Button(session.connected ? "Garmin settings" : "Connect Garmin") { setup = true }
            }
            HStack(spacing: 20) {
                preview(false)
                preview(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Picker("Default style", selection: Binding(get: { session.appearance },
                                                           set: { session.changeAppearance($0) })) {
                    ForEach(RunAppearance.looks, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                if let warning = session.appearanceError {
                    Text(warning).foregroundStyle(.red)
                } else if smallOptions.appearance != .useApp || mediumOptions.appearance != .useApp {
                    Text("Choose Match app in Edit Widget to use this style on a customized widget.")
                        .foregroundStyle(.secondary).font(.callout)
                }
            }
            if session.connected {
                HStack {
                    Toggle("Refresh every 30 minutes", isOn: session.autoBinding)
                        .toggleStyle(.switch)
                    Spacer()
                    Button("Refresh now") { Task { await session.sync() } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                HStack {
                    ForEach(Snapshot.Example.allCases, id: \.self) { mode in
                        Button { session.showSample(mode) } label: {
                            HStack(spacing: 4) {
                                if mode == session.mode { Image(systemName: "checkmark") }
                                Text(mode.rawValue)
                            }
                        }
                    }
                    Spacer()
                    Button("Refresh sample") { session.publish(.fixture(session.mode)) }
                        .buttonStyle(.borderedProminent)
                }
            }
            HStack {
                if let run = session.value?.last {
                    Text("Last run  " + String(run.startTimeLocal.prefix(10)))
                }
                Spacer()
                Text(session.status)
            }.foregroundStyle(.secondary)
            if let value = session.value, !value.sample {
                HStack {
                    Label(session.mapStatus, systemImage: "map")
                    Spacer()
                    Text("Updated " + value.updated.formatted(date: .abbreviated, time: .shortened))
                }.foregroundStyle(.secondary)
            }
            Text(session.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let notes = session.value?.availability, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(notes, id: \.self) { note in Text(note).fixedSize(horizontal: false, vertical: true) }
                }.foregroundStyle(.secondary).font(.callout)
            }
            Divider()
            HStack {
                if statusUnavailable {
                    Text("Couldn’t check widget sizes. Try again.")
                } else if let installedSizes, !installedSizes.isEmpty {
                    Label("Active widgets  ·  " + installedSizes.joined(separator: "  ·  "), systemImage: "rectangle.grid.1x2")
                    Spacer()
                    Text("Control-click a widget to edit it.")
                } else {
                    Text(installedSizes == nil ? "Checking widgets…" : "Control-click the desktop, choose Edit Widgets and search for Garmin Mac Widget.")
                }
                Spacer()
                Button { checkWidgets() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain).help("Check widget sizes").accessibilityLabel("Check widget sizes")
            }
            .foregroundStyle(.secondary).font(.callout)
        }.frame(width: 528).padding(26).fixedSize().disabled(session.busy)
        .task(id: scenePhase) { checkWidgets() }
        .onChange(of: session.value?.updated) { checkWidgets() }
        .sheet(isPresented: $setup) { Setup(session: session) }
        .onOpenURL { url in
            guard url.scheme == "garminmacwidget", url.host == "summary" else { return }
            NSApp.activate()
            if !session.connected && !session.busy { setup = true }
        }
    }

    private func checkWidgets() {
        WidgetCenter.shared.getCurrentConfigurations { result in
            let infos = try? result.get()
            let ours = infos?.filter { $0.kind == Store.kind } ?? []
            let families = ours.map(\.family)
            let names = [(WidgetFamily.systemSmall, "Small"), (.systemMedium, "Medium")]
                .compactMap { families.contains($0.0) ? $0.1 : nil }
            // The app previews the first instance of each family. WidgetKit
            // independently persists every copy of a widget on the desktop.
            func options(_ family: WidgetFamily) -> WidgetOptions {
                ours.first { $0.family == family }?.widgetConfigurationIntent(of: GarminDisplayIntent.self)?.rawOptions
                    ?? WidgetOptions(appearance: .useApp)
            }
            let small = options(.systemSmall), medium = options(.systemMedium)
            Task { @MainActor in
                statusUnavailable = infos == nil
                guard infos != nil else { return }
                installedSizes = names
                smallOptions = small
                mediumOptions = medium
            }
        }
    }

    private func preview(_ medium: Bool) -> some View {
        let options = (medium ? mediumOptions : smallOptions).resolving(session.appearance)
        return Button { setup = true } label: {
            Face(value: session.value, now: .now, medium: medium, options: options)
                .frame(width: medium ? 344 : 164, height: 164).background(Paper(appearance: options.appearance))
                .clipShape(.rect(cornerRadius: 22)).shadow(color: .black.opacity(0.09), radius: 6, y: 3)
        }.buttonStyle(.plain).help(session.connected ? "Garmin settings" : "Connect Garmin")
    }
}

struct Setup: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var issue: String?
    @State private var automatic: Bool
    @State private var streets: Bool
    @State private var atLogin = false
    @State private var loginNotice = ""
    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    init(session: Session) {
        self.session = session
        _automatic = State(initialValue: session.connected ? session.automatic : true)
        _streets = State(initialValue: session.streets)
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
            Toggle("Refresh every 30 minutes and when due after wake", isOn: $automatic)
            Text("Closing the window keeps the app in the menu bar. Quitting stops refresh. Your route and recovery appear on your desktop.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("Include streets from Apple Maps", isOn: $streets)
            Text("Shows the route over streets on both sizes. Sends the run area to Apple.")
                .font(.callout).foregroundStyle(.secondary)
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
            if await session.sync(key: supplied, enable: automatic, map: streets) {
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
