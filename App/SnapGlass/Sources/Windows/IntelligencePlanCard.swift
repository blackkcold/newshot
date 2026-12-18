import PlusAPI
import SwiftUI

/// The subscription surface, or an honest statement that this build has none.
///
/// Settings never invents a plan, a price, or a quota. When the hosted module
/// installs its view through ``FlowPlanHost`` this card shows it without a second
/// title: the hosted view already names its own section, so only the card's
/// VoiceOver name is kept. Otherwise the card says there is no storefront and
/// points at what already works for free.
struct IntelligencePlanCard: View {
    var body: some View {
        if FlowPlanHost.isAvailable, let builder = FlowPlanHost.builder {
            prefs {
                hostedPlan(builder)
            }
        }
    }

    /// The hosted plan, if any, is the whole card. A build without a storefront
    /// should not show developer wording or an unusable subscription shell.
    @ViewBuilder private func prefs<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        PreferencesCard {
            content()
        }
    }

    /// The hosted view, with the card's name kept for VoiceOver but no visual
    /// header above it.
    ///
    /// `children: .contain` keeps every control inside the hosted view reachable
    /// as its own element; the label only names the group, so nothing becomes a
    /// single opaque block.
    private func hostedPlan(_ builder: FlowPlanHost.PlanViewBuilder) -> some View {
        builder()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Subscription"))
    }

}
