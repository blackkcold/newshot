import Foundation
import SharedKit

/// One independently chosen Intelligence capability.
///
/// Every case owns its own stored switch, its own default (off), and its own
/// consent. Nothing here grants an entitlement, a quota, or a payment: the two
/// cloud cases additionally require ``FlowCloudStatus/current`` to describe a
/// configured service before they can be turned on at all.
///
/// The raw values are stable identifiers shared by the Settings page, the search
/// index, and the change notification, so renaming a case must keep its raw value.
public enum FlowFeature: String, CaseIterable, Identifiable, Sendable {
    /// Lift a confirmed capture as a temporary copy that is never saved.
    case lift
    /// Offer the last confirmed area again on the same display.
    case reuse
    /// Select parts of a lifted capture.
    case parts
    /// Collect several confirmed captures into one temporary group.
    case batch
    /// Offer one suggestion after a capture, inside a surface the user opened.
    case suggestions
    /// Give a new recording a title on this Mac.
    case autoTitle
    /// Keep a searchable index of the library on this Mac.
    case localIndex
    /// Use on-device speech recognition.
    case speech
    /// Persist searchable transcripts for the local index.
    case searchableText
    /// Persist visual similarity features for the local index.
    case visualIndex
    /// Send chosen evidence for cloud text recognition.
    case hostedText
    /// Send chosen evidence for cloud image analysis.
    case hostedImage

    /// Stable identifier used by the search index and the change record.
    public var id: String { rawValue }

    /// The stored preference this case reads and writes.
    public var preferenceKey: String {
        switch self {
        case .lift: PreferenceKeys.flowLift
        case .reuse: PreferenceKeys.flowReuse
        case .parts: PreferenceKeys.flowParts
        case .batch: PreferenceKeys.flowBatch
        case .suggestions: PreferenceKeys.flowSuggestions
        case .autoTitle: PreferenceKeys.flowAutoTitle
        case .localIndex: PreferenceKeys.flowLocalIndex
        case .speech: PreferenceKeys.flowSpeech
        case .searchableText: PreferenceKeys.flowSearchableText
        case .visualIndex: PreferenceKeys.flowVisualIndex
        case .hostedText: PreferenceKeys.flowHostedText
        case .hostedImage: PreferenceKeys.flowHostedImage
        }
    }

    /// The switches that must be on before this one can be chosen.
    ///
    /// Requirements are never satisfied by turning a child on: a child stays
    /// disabled until the user turns its parent on themselves. That keeps one
    /// choice from silently granting a wider one.
    public var requirements: [FlowFeature] {
        switch self {
        case .reuse, .parts, .batch, .suggestions: [.lift]
        case .searchableText, .visualIndex: [.localIndex]
        case .autoTitle, .lift, .localIndex, .speech, .hostedText, .hostedImage: []
        }
    }

    /// The switches this one holds up, in display order.
    public var dependents: [FlowFeature] {
        FlowFeature.allCases.filter { $0.requirements.contains(self) }
    }

    /// Whether this build actually implements the capability behind the switch.
    ///
    /// Two entries are placeholders on purpose: this build has no suggestion
    /// engine and produces no visual similarity features. Their switches stay in
    /// the page so a stored choice survives a future build, but they can never be
    /// turned on here — and a placeholder is never satisfied by its parent, so a
    /// parent switch cannot cascade one into existence.
    public var isOfferedInThisBuild: Bool {
        switch self {
        case .suggestions, .visualIndex: false
        case .lift, .reuse, .parts, .batch, .autoTitle, .localIndex, .speech, .searchableText,
            .hostedText, .hostedImage:
            true
        }
    }

    /// The switches this build can actually turn on, in display order.
    public static var offeredInThisBuild: [FlowFeature] {
        allCases.filter(\.isOfferedInThisBuild)
    }

    /// Whether this case sends anything off the Mac.
    public var isCloud: Bool {
        self == .hostedText || self == .hostedImage
    }
}
