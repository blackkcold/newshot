import Foundation

/// Decides what onboarding shows next.
///
/// Pure logic: no AppKit, no defaults, no clock. The ordering below is the
/// contract, and each step exists because getting it wrong is a real failure
/// mode rather than a matter of taste.
public enum OnboardingPolicy {
    /// Onboarding content version this build ships.
    public static let currentContentVersion = 1

    /// Minimum gap between two rotating tips.
    public static let tipInterval: TimeInterval = 12 * 60 * 60

    /// Resolves the single next thing to show.
    ///
    /// Order is priority:
    /// 1. Never interrupt a capture or recording.
    /// 2. A Mac that already holds the user's work adopts onboarding silently:
    ///    saved screenshots, library metadata or recordings are proof the app has
    ///    been used, and a guide on top of that is the "new install" greeting a
    ///    returning user should never see again.
    /// 3. When the evidence cannot be read, show nothing. Guessing "new user"
    ///    nags a returning user; guessing "returning" hides the guide from a
    ///    genuine new one. Quiet is the only honest branch.
    /// 4. A guide the user closed stays closed across launches. Closing is a
    ///    decision, and re-opening it on the next update is the loop that made
    ///    updates feel like a reset.
    /// 5. A new content version re-shows the guide only when no saved work
    ///    exists. Users with work get new features from their release notes and
    ///    the menu's replay row, not from a repeat of the welcome flow.
    /// 6. The coach follows any guide dismissal, including the red close button.
    /// 7. The tutorial is chained; no step is skipped.
    /// 8. Tips are the last resort and stay silent until the tutorial is done.
    ///
    /// - Parameters:
    ///   - state: Persisted onboarding state.
    ///   - context: Current moment's facts.
    /// - Returns: The action to perform, or `.none`.
    public static func action(for state: OnboardingState, context: OnboardingContext) -> OnboardingAction {
        if context.isCapturingOrRecording {
            return .none
        }

        if let welcome = welcomeAction(for: state, context: context) {
            return welcome
        }

        if context.welcomeJustDismissed, !state.menubarCoachShown {
            return .showMenuBarCoach
        }

        if context.welcomeJustDismissed, state.welcomeCompletedAt == nil {
            // Unfinished onboarding that the user closed this launch: stop here
            // rather than start a tutorial the guide never introduced.
            return .none
        }

        if state.welcomeCompletedAt == nil, state.welcomeDismissedAt != nil {
            // A dismissed guide must not turn into a tutorial on the next launch:
            // the user asked for quiet, not for a different hint.
            return .none
        }

        if let step = activeTutorialStep(for: state, context: context) {
            return .showTutorialStep(step)
        }

        if shouldShowTip(state: state, context: context),
            let tip = OnboardingTips.next(shownIDs: state.tipsShown)
        {
            return .showTip(id: tip.id)
        }

        return .none
    }

    /// The guide decision, or `nil` when the welcome step owes nothing.
    ///
    /// Kept separate so `action` stays a readable priority list: the welcome
    /// branch has the most conditions and is the one that must never be reordered
    /// by accident.
    private static func welcomeAction(
        for state: OnboardingState,
        context: OnboardingContext
    ) -> OnboardingAction? {
        if state.welcomeCompletedAt == nil {
            switch context.usageEvidence {
            case .found:
                // Existing work turns the guide into a lie. Finish onboarding
                // without a window so the tutorial and the coach stay quiet too.
                return .adoptExistingUser
            case .unknown:
                // Explicitly box `.none` as the action: a bare `.none` here would
                // read as `Optional.none` and fall through to the tutorial.
                return OnboardingAction.none
            case .none:
                break
            }

            let wasDismissed = state.welcomeDismissedAt != nil || context.welcomeJustDismissed
            guard !wasDismissed else { return nil }
            let reason: WelcomeReason = context.isTranslocated ? .translocated : .firstRun
            return .showGuide(reason, resumeAt: GuidePage.clamped(state.guidePage.rawValue))
        }

        if state.contentVersion < currentContentVersion, context.usageEvidence != .found,
            !context.welcomeJustDismissed
        {
            return .showGuide(.contentUpdate, resumeAt: .location)
        }

        return nil
    }

    /// The tutorial step to present, or `nil` when the tutorial owes nothing.
    ///
    /// The last step has no successor, so it stays pending until the caller marks
    /// the tutorial complete after the shelf hint is handled.
    private static func activeTutorialStep(
        for state: OnboardingState,
        context: OnboardingContext
    ) -> TutorialStep? {
        guard state.tutorialCompletedAt == nil else { return nil }

        switch state.tutorialStep {
        case .none:
            guard context.screenPermissionGranted else { return nil }
            return .pressShortcut
        case .pressShortcut:
            // A user who already captured this launch has nothing left to learn
            // here; `didPublishCapture` also covers a capture started from the guide.
            guard context.didPublishCapture, context.hasEverCapturedThisLaunch else { return nil }
            return .editorHint
        case .editorHint:
            guard context.shelfVisible else { return nil }
            return .shelfDrag
        case .shelfDrag:
            return nil
        }
    }

    /// The tip the menu bar should show inline, if any.
    ///
    /// Same conditions as the automated `.showTip` path, exposed separately because
    /// the menu renders the tip inline when the user opens it rather than presenting
    /// a panel. Keeping one implementation means the two surfaces cannot disagree
    /// about which tip is next.
    ///
    /// - Parameters:
    ///   - state: Persisted onboarding state.
    ///   - context: Current moment's facts.
    /// - Returns: The next tip, or `nil` when the menu should show none.
    public static func menuTip(for state: OnboardingState, context: OnboardingContext) -> OnboardingTip? {
        guard !context.isCapturingOrRecording else { return nil }
        guard state.welcomeCompletedAt != nil else { return nil }
        guard state.contentVersion >= currentContentVersion else { return nil }
        guard shouldShowTip(state: state, context: context) else { return nil }
        return OnboardingTips.next(shownIDs: state.tipsShown)
    }

    /// Whether a rotating tip may appear now.
    private static func shouldShowTip(state: OnboardingState, context: OnboardingContext) -> Bool {
        guard state.launchCount >= 2 else { return false }
        guard state.tutorialCompletedAt != nil else { return false }
        guard !context.alreadyShowedCoachThisLaunch else { return false }
        guard OnboardingTips.next(shownIDs: state.tipsShown) != nil else { return false }
        guard let last = state.lastCoachAt else { return true }
        return context.now.timeIntervalSince(last) >= tipInterval
    }
}
