import AppKit
import SharedKit

/// The live system backdrop behind the quick menu.
///
/// `NSVisualEffectView` builds its effect layers on the first display pass, not
/// when the view is attached, so the strip runs on a short retry ladder. The
/// material is reduced to its single `gaussianBlur` filter and the material's
/// tint/chameleon layers are hidden, which leaves a plain, live window-server
/// blur with no system color.
///
/// This touches undocumented Core Animation names (`CABackdropLayer`, the
/// `gaussianBlur` filter). Every step is defensive: a missing layer or filter
/// reports `false` through ``onCapability`` and the panel falls back to the
/// stock material. Nothing here prompts for a permission or captures pixels.
@MainActor
final class FogMenuLiveBackdropView: NSVisualEffectView {
    /// Blur radius passed to the private filter, in points.
    ///
    /// The panel assigns the stored preference before the view is attached, so
    /// the first display pass already uses the user's choice.
    var blurRadius: CGFloat = FogMenuPreferences.defaultBlurRadius

    /// Called once: `true` when the live blur was applied, `false` when this OS
    /// does not expose a strippable backdrop and the material must be used.
    var onCapability: ((Bool) -> Void)?

    private var scheduled = false
    private var didApply = false
    private var didReport = false
    private var loggedMissing = false
    private let logger = Logger(category: "fogMenuLiveBackdrop")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        blendingMode = .behindWindow
        material = .underWindowBackground
        state = .active
        isEmphasized = false
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleRetries()
    }

    override func layout() {
        super.layout()
        applyLiveBlur()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyLiveBlur()
    }

    /// Retries cover AppKit's first display pass, where the backdrop is born.
    ///
    /// The ladder is short on purpose: the panel is already on screen with the
    /// effect view's stock material, and a slow success is worse than an honest
    /// fallback to that material.
    private func scheduleRetries() {
        guard !scheduled else { return }
        scheduled = true
        logger.info(
            "live backdrop start sharing=\(window?.sharingType.rawValue ?? 999) frame=\(frame)"
        )
        Task { @MainActor [weak self] in
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !self.didApply else { return }
                self.applyLiveBlur()
            }
            guard let self, !self.didApply else { return }
            self.logger.error(
                "live backdrop unavailable sharing=\(self.window?.sharingType.rawValue ?? 999)"
            )
            self.report(false)
        }
    }

    private func applyLiveBlur() {
        guard window != nil, let root = layer else { return }
        layoutSubtreeIfNeeded()
        guard let backdrop = Self.firstBackdrop(in: root) else {
            if !loggedMissing {
                loggedMissing = true
                logger.info(
                    "no backdrop sharing=\(window?.sharingType.rawValue ?? 999) "
                        + "tree=\(Self.layerSummary(root))"
                )
            }
            return
        }
        guard let blur = Self.gaussianBlur(in: backdrop) else {
            logger.error("no gaussianBlur filters=\(Self.filterNames(backdrop))")
            report(false)
            return
        }

        backdrop.backgroundColor = nil
        backdrop.filters = [blur]
        _ = FogMenuSetValue(blur, "inputRadius", NSNumber(value: Double(blurRadius)))
        _ = FogMenuSetValue(blur, "inputNormalizeEdges", NSNumber(value: true))
        Self.hideTintSiblings(of: backdrop)

        if !didApply {
            didApply = true
            logger.info(
                "live backdrop applied radius=\(blurRadius) filters=\(Self.filterNames(backdrop))"
            )
            onCapability?(true)
        }
    }

    private func report(_ available: Bool) {
        guard !didReport else { return }
        didReport = true
        onCapability?(available)
    }

    private static func firstBackdrop(in root: CALayer) -> CALayer? {
        var found: CALayer?
        func walk(_ layer: CALayer) {
            guard found == nil else { return }
            if NSStringFromClass(type(of: layer)).contains("Backdrop") {
                found = layer
                return
            }
            for sub in layer.sublayers ?? [] { walk(sub) }
        }
        walk(root)
        return found
    }

    private static func gaussianBlur(in backdrop: CALayer) -> Any? {
        (backdrop.filters ?? []).first {
            let name = (($0 as AnyObject).value(forKey: "name") as? String) ?? ""
            // AppKit renames duplicate CAFilters ("gaussianBlur 2") when another
            // effect view in the process already owns the base name.
            return name.hasPrefix("gaussianBlur")
        }
    }

    private static func layerSummary(_ root: CALayer) -> String {
        var names: [String] = []
        func walk(_ layer: CALayer, _ depth: Int) {
            guard depth < 6 else { return }
            names.append(NSStringFromClass(type(of: layer)))
            for sub in layer.sublayers ?? [] { walk(sub, depth + 1) }
        }
        walk(root, 0)
        return names.joined(separator: ">")
    }

    private static func filterNames(_ backdrop: CALayer) -> [String] {
        (backdrop.filters ?? []).map {
            (($0 as AnyObject).value(forKey: "name") as? String) ?? "?"
        }
    }

    /// The material draws its color from leaf siblings of the backdrop.
    /// Hiding them leaves the blur alone; the backdrop itself is never hidden.
    private static func hideTintSiblings(of backdrop: CALayer) {
        for sibling in backdrop.superlayer?.sublayers ?? [] where sibling !== backdrop {
            if sibling.sublayers?.isEmpty ?? true {
                sibling.isHidden = true
            }
        }
    }
}
