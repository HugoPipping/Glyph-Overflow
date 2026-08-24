import AppKit
import Foundation
import ScreenSaver

/// Persistent settings. The app and the screensaver keep their own.
///
/// The whole configuration is stored as **one query string** — the same
/// vocabulary the original uses in its URLs. That choice does a lot of work:
/// the settings panel, the paste box, `--config` on the command line and the
/// saved preference are all the same format, so they can never disagree, and
/// "link fu" is not a special case bolted on the side.
///
/// ## Where it is stored, and why each side has its own
///
/// The screensaver runs inside `legacyScreenSaver`, which is sandboxed: its
/// home is a container, and anything it writes goes there. The app is not
/// sandboxed and has the real home directory.
///
/// This used to be one file, at an absolute path *inside the screensaver's
/// container*, which the app reached by spelling the path out. That did keep
/// the two in step, at a price: reaching into another application's container
/// is exactly what macOS asks permission for, so the app raised a "would like
/// to access data from other apps" prompt every time it started.
///
/// So each side now keeps its own store, at the same path relative to its own
/// home. Neither reads anything belonging to the other, and the screensaver is
/// self-contained. The two are kept in step by hand instead — which the whole
/// configuration being one link makes easy: copy it from Link-Fu on one side
/// and paste it on the other.
///
/// The consequence worth knowing about is that anything else derived from
/// `supportDirectory` is per-side too, imported glyph sets included: a glyph
/// set added in the app is not visible to the screensaver, and has to be
/// imported there as well.
///
/// `ScreenSaverDefaults` is still written alongside, and is what a brand-new
/// store is seeded from — which is how each side carries its own existing
/// settings over rather than starting blank.
final class Settings {

    static let shared = Settings()

    private static let suiteName = "com.hugo.glyphoverflow"
    private static let queryKey = "configQuery"
    private static let presetsKey = "presets"

    /// Posted whenever the configuration changes, so a live preview (or the
    /// screensaver itself) can pick it up without polling.
    static let didChange = Notification.Name("GlyphOverflowSettingsDidChange")

    private let defaults: UserDefaults?
    /// The pre-rename preference domain, read once during migration.
    private let legacyDefaults: UserDefaults?

    /// True when the store has been redirected — which only the tests do.
    ///
    /// Every read below falls back to `ScreenSaverDefaults` when the store has
    /// nothing to say, so that upgrading from an older arrangement does not
    /// silently reset someone's setup. Under a redirected store that fallback
    /// is a hole in the isolation the redirect exists to provide: a fresh test
    /// store has no presets, so the fallback handed the tests the real saved
    /// ones and a check on "the presets are now exactly this" failed the moment
    /// anybody saved a look in the app. Nothing was ever written to the real
    /// preferences — but reading them is enough to make a test depend on who is
    /// running it.
    private static var storeIsRedirected: Bool {
        ProcessInfo.processInfo.environment["GLYPH_SETTINGS_STORE"] != nil
    }

    private init() {
        defaults = ScreenSaverDefaults(forModuleWithName: Settings.suiteName)
        legacyDefaults = ScreenSaverDefaults(forModuleWithName: "com.hugo.matrixrain")
        seedStoreIfNeeded()
    }

    /// First run with a store of this side's own: seed it from whatever this
    /// side had saved, so an existing setup is not silently reset.
    ///
    /// Only ever this side's own data — see `olderStoreURLs`.
    private func seedStoreIfNeeded() {
        guard ProcessInfo.processInfo.environment["GLYPH_SETTINGS_STORE"] == nil else { return }
        guard !FileManager.default.fileExists(atPath: Settings.storeURL.path) else { return }

        for older in Settings.olderStoreURLs {
            guard let data = try? Data(contentsOf: older),
                  let plist = try? PropertyListSerialization.propertyList(
                      from: data, options: [], format: nil) as? [String: Any],
                  !plist.isEmpty
            else { continue }
            writeStore(plist)
            NSLog("[GlyphOverflow] carried settings over from %@", older.path)
            return
        }

        var seed: [String: Any] = [:]
        let query = defaults?.string(forKey: Settings.queryKey)
            ?? legacyDefaults?.string(forKey: Settings.queryKey)
        if let query, !query.isEmpty {
            seed[Settings.queryKey] = query
        }
        let presets = (defaults?.dictionary(forKey: Settings.presetsKey) as? [String: String])
            ?? (legacyDefaults?.dictionary(forKey: Settings.presetsKey) as? [String: String])
        if let presets, !presets.isEmpty {
            seed[Settings.presetsKey] = presets
        }
        guard !seed.isEmpty else { return }
        writeStore(seed)
        NSLog("[GlyphOverflow] seeded settings at %@", Settings.storeURL.path)
    }

    // MARK: - The store file

    /// True when running inside any app sandbox — the screensaver host is.
    private static var isSandboxed: Bool {
        NSHomeDirectory().contains("/Library/Containers/")
    }

    /// The directory the settings file lives in, and with it everything else
    /// this side keeps — generated glyph atlases, imported glyph sets.
    ///
    /// Derived from the store rather than built again, so redirecting the store
    /// in tests moves the whole lot to the throwaway location with it.
    static var supportDirectory: URL {
        storeURL.deletingLastPathComponent()
    }

    /// GLYPH_SETTINGS_STORE redirects the store. The test suite sets it,
    /// because otherwise running the tests writes to — and, at teardown, wipes
    /// — the real saved configuration. It did exactly that once.
    private static var storeURL: URL {
        if let override = ProcessInfo.processInfo.environment["GLYPH_SETTINGS_STORE"] {
            return URL(fileURLWithPath: override)
        }
        return defaultStoreURL
    }

    /// This side's own store, under this side's own home.
    ///
    /// One expression for both, and that is the point: the screensaver's home
    /// is its container and the app's is the real one, so the same path gives
    /// two independent files with neither side reading the other's.
    private static var defaultStoreURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/GlyphOverflow", isDirectory: true)
            .appendingPathComponent("settings.plist")
    }

    /// Stores from earlier arrangements, read once on first run.
    ///
    /// Only the pre-rename one is left. The old *shared* file lived in the
    /// screensaver's container, which is the screensaver's own home, so for
    /// that side the new path and the old one are the same file and there is
    /// nothing to carry over. The app deliberately does not go looking for it:
    /// that file is in someone else's container, and asking for it is the
    /// permission prompt this change exists to remove. The app is seeded from
    /// its own preferences instead.
    private static var olderStoreURLs: [URL] {
        guard isSandboxed else { return [] }
        return [URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/MatrixRain", isDirectory: true)
            .appendingPathComponent("settings.plist")]
    }

    private func readStore() -> [String: Any] {
        guard let data = try? Data(contentsOf: Settings.storeURL),
              let plist = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any]
        else { return [:] }
        return plist
    }

    @discardableResult
    private func writeStore(_ contents: [String: Any]) -> Bool {
        let url = Settings.storeURL
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(
                fromPropertyList: contents, format: .binary, options: 0)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            NSLog("[GlyphOverflow] could not write settings to %@: %@",
                  url.path, error.localizedDescription)
            return false
        }
    }

    // MARK: - Configuration

    /// The saved configuration, as a query string.
    var queryString: String {
        get {
            if let stored = readStore()[Settings.queryKey] as? String { return stored }
            // No store yet — fall back to whatever this side saved before, so
            // upgrading does not silently reset someone's setup.
            if Settings.storeIsRedirected { return "" }
            return defaults?.string(forKey: Settings.queryKey) ?? ""
        }
        set {
            guard newValue != queryString else { return }
            if !isRestoring { record(queryString) }
            var store = readStore()
            store[Settings.queryKey] = newValue
            writeStore(store)

            defaults?.set(newValue, forKey: Settings.queryKey)
            defaults?.synchronize()

            NotificationCenter.default.post(name: Settings.didChange, object: nil)
        }
    }

    /// Parameters as a dictionary, for editing.
    ///
    /// Upgraded on the way out as well as on the way in, so a configuration
    /// saved years ago reads as today's names even before anything is touched,
    /// and a retired name can never be written back.
    var parameters: [String: String] {
        get { ConfigParams.upgrade(ConfigParams.parameters(from: queryString)) }
        set { queryString = Settings.encode(ConfigParams.upgrade(newValue)) }
    }

    /// The configuration actually in effect.
    ///
    /// GLYPH_CONFIG wins when present so the preview harness and the capture
    /// tool can override without disturbing saved settings. It is never set in
    /// the real screensaver — launchd does not pass a shell's environment on.
    var effectiveConfig: MatrixConfig {
        if let override = ProcessInfo.processInfo.environment["GLYPH_CONFIG"], !override.isEmpty {
            return ConfigParams.build(link: override).config
        }
        return ConfigParams.build(parameters).config
    }

    // MARK: - Undo
    //
    // Every setting on every page is one string, which is what makes this
    // small: a history is a stack of query strings, and undo is "put the last
    // one back". Nothing has to be recorded per control, and the history can
    // never disagree with the settings, because it *is* the settings.

    private var undoStack: [String] = []
    private var redoStack: [String] = []
    private var restoringDepth = 0
    private var lastRecordedKey: String?
    private var lastRecordedAt: TimeInterval = 0

    /// How many steps back it is possible to go.
    static let historyLimit = 100

    /// How long after a change to the same setting a further change is still
    /// part of the same act. Covers the arrow keys and a value typed digit by
    /// digit; a drag is caught by the mouse state instead.
    private static let gestureWindow: TimeInterval = 0.7

    /// The setting about to be changed, for the coalescing below.
    ///
    /// Set by `set` immediately before the write, because that is the only
    /// caller that knows which one control moved — everything else replaces
    /// the whole configuration and is one step whatever it touched.
    private var pendingKey: String?

    private var isRestoring: Bool { restoringDepth > 0 }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// One step per act, not per change.
    ///
    /// A slider drag sets its value on every mouse-moved event — a hundred
    /// writes between pressing and letting go, all of it one decision. So a
    /// change to the same setting while the mouse is down is folded into the
    /// step already on the stack, which holds the value from before the drag
    /// began. That is the value ⌘Z should come back to.
    private func record(_ previous: String) {
        let key = pendingKey
        pendingKey = nil
        let now = Date.timeIntervalSinceReferenceDate

        let type = NSApp?.currentEvent?.type
        let mouseIsDown = type == .leftMouseDragged || type == .leftMouseDown
        if let key, key == lastRecordedKey,
           mouseIsDown || now - lastRecordedAt < Settings.gestureWindow {
            lastRecordedAt = now
            redoStack.removeAll()
            return
        }

        undoStack.append(previous)
        if undoStack.count > Settings.historyLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        lastRecordedKey = key
        lastRecordedAt = now
    }

    @discardableResult
    func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        let current = queryString
        restore(previous)
        redoStack.append(current)
        return true
    }

    @discardableResult
    func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        let current = queryString
        restore(next)
        undoStack.append(current)
        return true
    }

    /// Puts a remembered configuration back without recording it.
    ///
    /// The depth counter rather than a plain flag: writing the settings posts
    /// `didChange`, every open window pulls itself back into line, and if one
    /// of them writes a setting while doing so — a popup snapping to a value
    /// it considers valid, say — that write must not become a new step or
    /// clear what is left to redo. It happens inside this call, so it is
    /// covered by it.
    private func restore(_ query: String) {
        restoringDepth += 1
        queryString = query
        restoringDepth -= 1
        lastRecordedKey = nil
    }

    /// Forgets the history. For the tests, which share one process.
    func clearHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
        lastRecordedKey = nil
    }

    func set(_ name: String, _ value: String?) {
        pendingKey = name
        // Upgraded on the way past. A configuration saved before a rename holds
        // both spellings the moment anything is changed, and two spellings of
        // one setting is a configuration that contradicts itself — which showed
        // up as controls that would not move. Touching anything now settles the
        // whole set on today's names, keeping what the old ones meant.
        var params = ConfigParams.upgrade(parameters)
        if let value, !value.isEmpty {
            params[name] = value
        } else {
            params.removeValue(forKey: name)
        }
        parameters = params
    }

    func value(_ name: String) -> String? {
        parameters[name]
    }

    func restoreDefaults() {
        queryString = ""
        basePreset = nil
    }

    /// Where the settings actually live, for diagnostics.
    var storeDescription: String {
        let url = Settings.storeURL
        let exists = FileManager.default.fileExists(atPath: url.path)
        return "\(url.path) (\(exists ? "present" : "missing"), "
            + "\(Settings.isSandboxed ? "sandboxed" : "not sandboxed"))"
    }

    // MARK: - Presets

    var presets: [String: String] {
        get {
            if let stored = readStore()[Settings.presetsKey] as? [String: String] {
                return Settings.upgraded(stored)
            }
            if Settings.storeIsRedirected { return [:] }
            return Settings.upgraded(
                defaults?.dictionary(forKey: Settings.presetsKey) as? [String: String] ?? [:])
        }
        set {
            var store = readStore()
            store[Settings.presetsKey] = newValue
            writeStore(store)

            defaults?.set(newValue, forKey: Settings.presetsKey)
            defaults?.synchronize()
        }
    }

    var presetNames: [String] {
        presets.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var all = presets
        all[trimmed] = queryString
        presets = all
        // Saving is the other way of arriving at a preset, so it becomes the
        // one every reset now measures against — otherwise saving your setup
        // and pressing reset would take a setting back to the preset you had
        // loaded before you saved, which is nobody's idea of a reset.
        basePreset = trimmed
    }

    func deletePreset(named name: String) {
        var all = presets
        all.removeValue(forKey: name)
        presets = all
        if basePreset == name { basePreset = nil }
    }

    func applyPreset(named name: String) {
        guard let query = presets[name] else { return }
        // Through the dictionary rather than straight into the store: a preset
        // saved before a rename or a retirement is upgraded as it is applied,
        // instead of putting yesterday's names back into today's settings.
        parameters = ConfigParams.parameters(from: query)
        basePreset = name
    }

    // MARK: - What a reset resets to
    //
    // A setting has up to three answers, and the reset button picks the first
    // that exists: what the preset you started from said, then what the chosen
    // version says, then the built-in default. Before this there was only the
    // version — so loading a preset, changing one slider and pressing reset
    // threw away the preset's value for that slider along with the change.
    //
    // Which means the panel has to remember which preset you started from.
    // Nothing did: `matchingPresetName` compares the whole query string, so the
    // moment one slider moves there is no preset any more. This is that memory,
    // and it is deliberately *not* a rain parameter — it says where the
    // settings came from, not what the rain should look like, so it lives
    // beside the query string rather than in it and never reaches a link.

    private static let baseKey = "basePreset"

    /// The preset the current settings were built on top of, if any.
    var basePreset: String? {
        get {
            guard let name = readStore()[Settings.baseKey] as? String,
                  presets[name] != nil else { return nil }
            return name
        }
        set {
            var store = readStore()
            if let newValue, presets[newValue] != nil {
                store[Settings.baseKey] = newValue
            } else {
                store.removeValue(forKey: Settings.baseKey)
            }
            writeStore(store)
        }
    }

    /// What `name` would be if nothing had been changed since the preset.
    ///
    /// `nil` means "the preset says nothing about this", which is also the
    /// answer when there is no preset — and `nil` is exactly what `set` wants
    /// in order to hand the setting back to the version.
    func baselineValue(_ name: String) -> String? {
        guard let base = basePreset, let query = presets[base] else { return nil }
        return ConfigParams.parameters(from: query)[name]
    }

    /// Whether this setting has been moved away from that baseline.
    ///
    /// Not "is it in the query string": with a preset loaded, every setting the
    /// preset carries is in the query string and none of them has been touched.
    func isOverridden(_ name: String) -> Bool {
        parameters[name] != baselineValue(name)
    }

    /// Puts one setting back to the baseline.
    func reset(_ name: String) {
        set(name, baselineValue(name))
    }

    /// The same, for a setting the original spells more than one way.
    ///
    /// A colour arrives as `cursorColor`, `cursorRGB` or `cursorHSL` depending
    /// on who wrote the link, and they are one setting: clearing the spelling
    /// this panel happens to write would leave another still saying something.
    func isOverridden(anyOf names: [String]) -> Bool {
        names.contains { isOverridden($0) }
    }

    func reset(anyOf names: [String]) {
        var params = ConfigParams.upgrade(parameters)
        for name in names { params.removeValue(forKey: name) }
        for name in names {
            if let baseline = baselineValue(name) { params[name] = baseline }
        }
        parameters = params
    }

    /// True once the settings have moved away from the preset they came from.
    var basePresetEdited: Bool {
        guard let base = basePreset, let query = presets[base] else { return false }
        return query != queryString
    }

    // MARK: - Presets for one part of the settings
    //
    // The presets above hold a whole configuration: applying one replaces
    // everything. That is right for "this is my setup" and wrong for "this is
    // the tube I like", which should be able to sit under any rain.
    //
    // So these save only the settings whose names begin with a given prefix,
    // and applying one leaves everything else alone. Written generally because
    // the argument will be the same the next time part of the panel grows
    // enough to want its own looks.

    private static func presetsKey(prefix: String) -> String { "presets-\(prefix)" }

    /// Every saved query brought up to today's names as it is read.
    ///
    /// Presets are the longest-lived thing here — the oldest of them predate
    /// two renames — and they are what a reset button measures against. Left
    /// alone, applying one puts yesterday's spellings back into the settings
    /// and every control that had been renamed reads as edited the moment it
    /// is loaded.
    private static func upgraded(_ saved: [String: String]) -> [String: String] {
        saved.mapValues { encode(ConfigParams.upgrade(ConfigParams.parameters(from: $0))) }
    }

    func presets(prefix: String) -> [String: String] {
        if let stored = readStore()[Settings.presetsKey(prefix: prefix)] as? [String: String] {
            return Settings.upgraded(stored)
        }
        if Settings.storeIsRedirected { return [:] }
        return Settings.upgraded(defaults?.dictionary(forKey: Settings.presetsKey(prefix: prefix))
            as? [String: String] ?? [:])
    }

    func presetNames(prefix: String) -> [String] {
        presets(prefix: prefix).keys
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private func setPresets(_ all: [String: String], prefix: String) {
        var store = readStore()
        store[Settings.presetsKey(prefix: prefix)] = all
        writeStore(store)
        defaults?.set(all, forKey: Settings.presetsKey(prefix: prefix))
        defaults?.synchronize()
    }

    /// Saves everything currently set whose name starts with `prefix`.
    ///
    /// A setting left at its default is not in the store at all, so it is not
    /// in the preset either — which is what makes applying one able to *clear*
    /// a setting rather than only overwrite it. See `applyPreset`.
    @discardableResult
    func savePreset(named name: String, prefix: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let mine = parameters.filter { $0.key.hasPrefix(prefix) }
        var all = presets(prefix: prefix)
        all[trimmed] = Settings.encode(mine)
        setPresets(all, prefix: prefix)
        return true
    }

    func deletePreset(named name: String, prefix: String) {
        var all = presets(prefix: prefix)
        all.removeValue(forKey: name)
        setPresets(all, prefix: prefix)
    }

    /// Applies one, clearing anything under the prefix it does not mention.
    ///
    /// Clearing first is the whole point. Without it a preset saved with no
    /// mask would leave the mask you happened to have on, and two presets
    /// applied one after the other would give a mixture of the pair rather than
    /// the second one.
    func applyPreset(named name: String, prefix: String) {
        guard let stored = presets(prefix: prefix)[name] else { return }
        var params = ConfigParams.upgrade(parameters)
        for key in params.keys where key.hasPrefix(prefix) { params.removeValue(forKey: key) }
        for (key, value) in ConfigParams.parameters(from: stored) { params[key] = value }
        parameters = params
    }

    /// The preset whose contents match the current settings, if any.
    var matchingPresetName: String? {
        let current = queryString
        return presetNames.first { presets[$0] == current }
    }

    /// Stable ordering, so the saved string does not churn between writes.
    static func encode(_ params: [String: String]) -> String {
        params
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\(escape($0.value))" }
            .joined(separator: "&")
    }

    /// The same escaping, for one value at a time — the Dojo writes a line
    /// per setting and needs each value to look exactly as it is saved.
    static func escaped(_ value: String) -> String { escape(value) }

    private static func escape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~,.")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
