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
        PreferencesCard {
            if FlowPlanHost.isAvailable, let builder = FlowPlanHost.builder {
                hostedPlan(builder)
            } else {
                placeholder
            }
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

    /// The state a build without a storefront shows, including its own header.
    @ViewBuilder private var placeholder: some View {
        PreferencesCardHeader(systemImage: "creditcard", title: "Subscription")

        IntelligenceStatusLine(
            systemImage: "shippingbox",
            text: "This build has no storefront.",
            tint: .secondary
        )

        PreferencesCardCaption(
            text: """
                Everything that runs on this Mac is complete on its own and needs no \
                subscription. A plan can only be shown by the module that owns the \
                storefront, and that module is not part of this build.
                """
        )
    }
}
