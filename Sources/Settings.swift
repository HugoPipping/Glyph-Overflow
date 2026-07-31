import Foundation
import ScreenSaver

/// Persistent settings, shared between the screensaver and the standalone app.
///
/// The whole configuration is stored as **one query string** — the same
/// vocabulary the original uses in its URLs. That choice does a lot of work:
/// the settings panel, the paste box, `--config` on the command line and the
/// saved preference are all the same format, so they can never disagree, and
/// "link fu" is not a special case bolted on the side.
///
/// ## Where it is stored, and why it isn't just UserDefaults
///
/// The screensaver runs inside `legacyScreenSaver`, which is sandboxed. Its
/// preference writes are redirected into
/// `~/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data/`,
/// while the standalone app — not sandboxed — writes to the real
/// `~/Library/Preferences`. Using `ScreenSaverDefaults` alone therefore gives
/// two independent files that never meet: settings changed in the app appear
/// to do nothing when the screensaver runs, which is exactly what happened.
///
/// So the store is one **plist file at an absolute path inside that
/// container**. The sandboxed screensaver reaches it as its own home; the app
/// reaches it by spelling the path out. Both end up on the same bytes.
/// `ScreenSaverDefaults` is still written as a fallback, so nothing is lost if
/// the container is unavailable.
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

    private init() {
        defaults = ScreenSaverDefaults(forModuleWithName: Settings.suiteName)
        legacyDefaults = ScreenSaverDefaults(forModuleWithName: "com.hugo.matrixrain")
        seedSharedStoreIfNeeded()
    }

    /// First run after the shared store was introduced: copy whatever this
    /// side had saved into it, so an existing setup is not silently reset.
    ///
    /// Whichever side runs first wins, and the two sides may have been out of
    /// step precisely because of the bug this store fixes — so after updating,
    /// it is worth confirming the settings once.
    private func seedSharedStoreIfNeeded() {
        guard ProcessInfo.processInfo.environment["GLYPH_SETTINGS_STORE"] == nil else { return }
        guard !FileManager.default.fileExists(atPath: Settings.storeURL.path) else { return }

        // Carry settings over from before the rename, if there are any.
        if let data = try? Data(contentsOf: Settings.legacyStoreURL),
           let plist = try? PropertyListSerialization.propertyList(
               from: data, options: [], format: nil) as? [String: Any],
           !plist.isEmpty {
            writeStore(plist)
            NSLog("[GlyphOverflow] carried settings over from %@", Settings.legacyStoreURL.path)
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
        NSLog("[GlyphOverflow] seeded shared settings at %@", Settings.storeURL.path)
    }

    // MARK: - Shared file

    /// True when running inside any app sandbox — the screensaver host is.
    private static var isSandboxed: Bool {
        NSHomeDirectory().contains("/Library/Containers/")
    }

    /// The one file both sides read and write.
    ///
    /// GLYPH_SETTINGS_STORE redirects it. The test suite sets that, because
    /// otherwise running the tests writes to — and, at teardown, wipes — the
    /// real saved configuration. It did exactly that once.
    /// The directory the settings file lives in, and with it anything else
    /// both sides of the app have to agree on — generated glyph atlases, for
    /// one. Derived from the store rather than rebuilt, so redirecting the
    /// store in tests moves the whole lot to the throwaway location.
    static var supportDirectory: URL {
        storeURL.deletingLastPathComponent()
    }

    private static var storeURL: URL {
        if let override = ProcessInfo.processInfo.environment["GLYPH_SETTINGS_STORE"] {
            return URL(fileURLWithPath: override)
        }
        return defaultStoreURL
    }

    private static var defaultStoreURL: URL {
        let base: String
        if isSandboxed {
            // Already inside a container; our own home is the shared location.
            base = NSHomeDirectory()
        } else {
            base = NSHomeDirectory()
                + "/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data"
        }
        return URL(fileURLWithPath: base)
            .appendingPathComponent("Library/Application Support/GlyphOverflow", isDirectory: true)
            .appendingPathComponent("settings.plist")
    }

    /// Where settings lived before this fork was renamed.
    ///
    /// The store path is keyed to the product name, so renaming would
    /// otherwise strand every saved setting and preset. Read once, on first
    /// run, and then never again.
    private static var legacyStoreURL: URL {
        let base = isSandboxed
            ? NSHomeDirectory()
            : NSHomeDirectory()
                + "/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data"
        return URL(fileURLWithPath: base)
            .appendingPathComponent("Library/Application Support/MatrixRain", isDirectory: true)
            .appendingPathComponent("settings.plist")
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
            if let shared = readStore()[Settings.queryKey] as? String { return shared }
            // Nothing shared yet — fall back to whatever this side saved
            // before, so upgrading does not silently reset someone's setup.
            return defaults?.string(forKey: Settings.queryKey) ?? ""
        }
        set {
            guard newValue != queryString else { return }
            var store = readStore()
            store[Settings.queryKey] = newValue
            writeStore(store)

            defaults?.set(newValue, forKey: Settings.queryKey)
            defaults?.synchronize()

            NotificationCenter.default.post(name: Settings.didChange, object: nil)
        }
    }

    /// Parameters as a dictionary, for editing.
    var parameters: [String: String] {
        get { ConfigParams.parameters(from: queryString) }
        set { queryString = Settings.encode(newValue) }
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
        return ConfigParams.build(link: queryString).config
    }

    func set(_ name: String, _ value: String?) {
        var params = parameters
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
            if let shared = readStore()[Settings.presetsKey] as? [String: String] { return shared }
            return defaults?.dictionary(forKey: Settings.presetsKey) as? [String: String] ?? [:]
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
    }

    func deletePreset(named name: String) {
        var all = presets
        all.removeValue(forKey: name)
        presets = all
    }

    func applyPreset(named name: String) {
        guard let query = presets[name] else { return }
        queryString = query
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

    private static func escape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~,.")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
