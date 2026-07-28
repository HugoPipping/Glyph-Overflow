import Foundation
import ScreenSaver

/// Persistent settings.
///
/// The whole configuration is stored as **one query string** — the same
/// vocabulary the original uses in its URLs. That choice does a lot of work:
/// the settings panel, the paste box, `--config` on the command line and the
/// saved preference are all the same format, so they can never disagree, and
/// "link fu" is not a special case bolted on the side.
///
/// Preferences live in ScreenSaverDefaults rather than UserDefaults.standard;
/// inside the screensaver sandbox the latter writes somewhere the screensaver
/// host cannot read back.
final class Settings {

    static let shared = Settings()

    private static let suiteName = "com.hugo.matrixrain"
    private static let key = "configQuery"
    private static let presetsKey = "presets"

    /// Posted whenever the configuration changes, so a live preview (or the
    /// screensaver itself) can pick it up without polling.
    static let didChange = Notification.Name("MatrixRainSettingsDidChange")

    private let defaults: UserDefaults?

    private init() {
        defaults = ScreenSaverDefaults(forModuleWithName: Settings.suiteName)
    }

    /// The saved configuration, as a query string.
    var queryString: String {
        get { defaults?.string(forKey: Settings.key) ?? "" }
        set {
            guard newValue != queryString else { return }
            defaults?.set(newValue, forKey: Settings.key)
            defaults?.synchronize()
            NotificationCenter.default.post(name: Settings.didChange, object: nil)
        }
    }

    // MARK: - Presets

    /// Saved configurations, name -> query string.
    var presets: [String: String] {
        get { defaults?.dictionary(forKey: Settings.presetsKey) as? [String: String] ?? [:] }
        set {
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

    /// Parameters as a dictionary, for editing.
    var parameters: [String: String] {
        get { ConfigParams.parameters(from: queryString) }
        set { queryString = Settings.encode(newValue) }
    }

    /// The configuration actually in effect.
    ///
    /// MATRIX_CONFIG wins when present so the preview harness and the capture
    /// tool can override without disturbing saved settings. It is never set in
    /// the real screensaver — launchd does not pass a shell's environment on —
    /// which is exactly why these settings have to exist.
    var effectiveConfig: MatrixConfig {
        if let override = ProcessInfo.processInfo.environment["MATRIX_CONFIG"], !override.isEmpty {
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
