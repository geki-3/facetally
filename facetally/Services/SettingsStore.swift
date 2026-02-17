import Foundation
import Combine

struct CountingSettings {
    var subjectPriorityEnabled: Bool
    var topN: Int
}

final class SettingsStore: ObservableObject {
    private enum Keys {
        static let subjectPriorityEnabled = "counting.subjectPriorityEnabled"
        static let subjectTopN = "counting.subjectTopN"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        registerDefaultsIfNeeded()
    }

    func load() -> CountingSettings {
        CountingSettings(
            subjectPriorityEnabled: defaults.bool(forKey: Keys.subjectPriorityEnabled),
            topN: max(1, defaults.integer(forKey: Keys.subjectTopN))
        )
    }

    func setSubjectPriorityEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.subjectPriorityEnabled)
    }

    func setTopN(_ value: Int) {
        defaults.set(max(1, value), forKey: Keys.subjectTopN)
    }

    private func registerDefaultsIfNeeded() {
        defaults.register(defaults: [
            Keys.subjectPriorityEnabled: true,
            Keys.subjectTopN: 2
        ])
    }
}
