import Combine
import Foundation
import SharedKit

extension Notification.Name {
    /// Posted on the main actor after one or more Intelligence choices change.
    ///
    /// The notification carries a ``FlowPreferencesChange`` under
    /// ``FlowPreferencesChange/userInfoKey``. Consumers that only need the current
    /// state can read ``FlowPreferences/shared`` instead; the notification exists so
    /// a module can react to a revocation without polling.
    public static let flowPreferencesChanged = Notification.Name(
        "com.snapglass.flowPreferencesChanged"
    )
}

/// What one edit changed, in a form that can cross an actor boundary.
public struct FlowPreferencesChange: Sendable, Equatable {
    /// The user information key holding this value.
    public static let userInfoKey = "flowPreferencesChange"

    /// Every switch whose stored value changed in this edit.
    public let changed: Set<FlowFeature>
    /// The switches turned off because a requirement was turned off.
    public let disabled: Set<FlowFeature>
    /// Monotonic counter, so a late observer can order two edits.
    public let generation: UInt64

    /// Creates a change record.
    public init(changed: Set<FlowFeature>, disabled: Set<FlowFeature>, generation: UInt64) {
        self.changed = changed
        self.disabled = disabled
        self.generation = generation
    }
}

/// The single source of truth for every Intelligence consent switch.
///
/// All twelve choices default to off, are stored one key each, and are written
/// through one entry point so a revocation can also turn off whatever depended on
/// it. Nothing is enabled at launch, by a system permission, an update, a plan, or
/// a previous install.
///
/// Requirements are enforced on the way in and cascaded on the way out:
/// turning `lift` off turns off `reuse`, `parts`, `batch`, and `suggestions`, and
/// turning `localIndex` off turns off `searchableText` and `visualIndex`.
///
/// A case this build does not implement is refused on the way in and repaired to
/// off when the store loads, so neither a stale preference nor a programmatic
/// caller can turn a placeholder on here.
@MainActor
public final class FlowPreferences: ObservableObject {
    /// The app-wide instance. Reading it also applies the revocation rules that
    /// depend on this build's cloud state.
    public static let shared = FlowPreferences()

    @Published private var values: [FlowFeature: Bool]

    private let defaults: UserDefaults
    private var generation: UInt64 = 0

    /// Creates a store over `defaults`, used by tests to stay off the real domain.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        var loaded: [FlowFeature: Bool] = [:]
        for feature in FlowFeature.allCases {
            loaded[feature] = defaults.bool(forKey: feature.preferenceKey)
        }
        values = loaded

        // Repair stored state that this build could not honour: a case this build
        // does not implement, a cloud choice with no configured service, or a child
        // whose parent is off. This is a revocation, not a preference edit, so it
        // persists without a notification.
        for feature in FlowFeature.allCases where values[feature] == true {
            let notOffered = !feature.isOfferedInThisBuild
            let parentMissing = feature.requirements.contains { values[$0] != true }
            let cloudMissing = feature.isCloud && !FlowCloudStatus.current.isAvailable
            guard notOffered || parentMissing || cloudMissing else { continue }
            values[feature] = false
            defaults.set(false, forKey: feature.preferenceKey)
        }
    }

    // MARK: - Choices

    /// Whether a confirmed capture may be lifted as a temporary copy.
    public var lift: Bool { isOn(.lift) }
    /// Whether the last confirmed area may be offered again.
    public var reuse: Bool { isOn(.reuse) }
    /// Whether parts of a lifted capture may be selected.
    public var parts: Bool { isOn(.parts) }
    /// Whether several captures may be collected into one group.
    public var batch: Bool { isOn(.batch) }
    /// Whether a suggestion may be offered after a capture.
    public var suggestions: Bool { isOn(.suggestions) }
    /// Whether new recordings may be titled on this Mac.
    public var autoTitle: Bool { isOn(.autoTitle) }
    /// Whether the library may keep a searchable local index.
    public var localIndex: Bool { isOn(.localIndex) }
    /// Whether on-device speech recognition may be used.
    public var speech: Bool { isOn(.speech) }
    /// Whether searchable transcripts may be persisted.
    public var searchableText: Bool { isOn(.searchableText) }
    /// Whether visual similarity features may be persisted.
    public var visualIndex: Bool { isOn(.visualIndex) }
    /// Whether chosen evidence may be sent for cloud text recognition.
    public var hostedText: Bool { isOn(.hostedText) }
    /// Whether chosen evidence may be sent for cloud image analysis.
    public var hostedImage: Bool { isOn(.hostedImage) }

    /// The raw stored choice for one switch.
    public func isOn(_ feature: FlowFeature) -> Bool {
        values[feature] == true
    }

    /// The choice plus every requirement, which is what a feature should check.
    ///
    /// A cloud feature is inactive while no service is configured, even if a
    /// previous install left its switch on.
    public func isActive(_ feature: FlowFeature) -> Bool {
        guard isOn(feature) else { return false }
        if feature.isCloud, !FlowCloudStatus.current.isAvailable { return false }
        return feature.requirements.allSatisfy { isActive($0) }
    }

    /// Every switch that is currently in force.
    public var activeFeatures: Set<FlowFeature> {
        Set(FlowFeature.allCases.filter { isActive($0) })
    }

    // MARK: - Editing

    /// Sets one switch, refusing values the current choices or this build do not
    /// allow.
    ///
    /// Turning a switch on is refused when this build has no implementation for
    /// it, when a requirement is off, or when a cloud switch has no configured
    /// service. A refused request writes nothing, so a placeholder can never be
    /// left stored as on. Turning a switch off is always allowed and still
    /// cascades to whatever depended on it.
    ///
    /// - Returns: `true` when the request was applied, `false` when the build or
    ///   the current choices refuse it.
    @discardableResult
    public func set(_ feature: FlowFeature, to isOn: Bool) -> Bool {
        if isOn, !feature.isOfferedInThisBuild { return false }
        guard self.isOn(feature) != isOn else { return true }

        if isOn {
            guard feature.requirements.allSatisfy({ self.isOn($0) }) else { return false }
            if feature.isCloud, !FlowCloudStatus.current.isAvailable { return false }
        }

        var changed: Set<FlowFeature> = [feature]
        var disabled: Set<FlowFeature> = []
        values[feature] = isOn

        if !isOn {
            disableDependents(of: feature, changed: &changed, disabled: &disabled)
        }

        persist(changed)
        publish(changed: changed, disabled: disabled)
        return true
    }

    /// Turns every choice off at once.
    ///
    /// This is a consent edit, not a data command: files, recordings, and titles
    /// the user wrote stay where they are. Owners of derived data hide and clear
    /// what the choice allowed when they observe the change.
    public func turnEverythingOff() {
        let changed = Set(FlowFeature.allCases.filter { isOn($0) })
        guard !changed.isEmpty else { return }

        for feature in changed {
            values[feature] = false
        }

        persist(changed)
        publish(changed: changed, disabled: changed)
    }

    // MARK: - Internals

    private func disableDependents(
        of feature: FlowFeature,
        changed: inout Set<FlowFeature>,
        disabled: inout Set<FlowFeature>
    ) {
        for dependent in feature.dependents where isOn(dependent) {
            values[dependent] = false
            changed.insert(dependent)
            disabled.insert(dependent)
            disableDependents(of: dependent, changed: &changed, disabled: &disabled)
        }
    }

    private func persist(_ changed: Set<FlowFeature>) {
        for feature in changed {
            defaults.set(isOn(feature), forKey: feature.preferenceKey)
        }
    }

    private func publish(changed: Set<FlowFeature>, disabled: Set<FlowFeature>) {
        generation &+= 1
        let change = FlowPreferencesChange(
            changed: changed,
            disabled: disabled,
            generation: generation
        )
        NotificationCenter.default.post(
            name: .flowPreferencesChanged,
            object: self,
            userInfo: [FlowPreferencesChange.userInfoKey: change]
        )
    }
}
