import PlusAPI
import SwiftUI

/// Public neutral locked/unavailable surface for table automation.
///
/// When a closed extension installs an unlock view, that provider-owned surface
/// is shown; otherwise the public copy names only neutral capability reasons.
/// No private module name, endpoint, price or fake purchase control appears here.
@MainActor
struct TableAutomationLockedView: View {
    @ObservedObject var registry: PlusCapabilityRegistry
    var onClose: (() -> Void)?

    init(
        registry: PlusCapabilityRegistry = .shared,
        onClose: (() -> Void)? = nil
    ) {
        self.registry = registry
        self.onClose = onClose
    }

    var body: some View {
        let status = registry.status(for: .tableAutomation)
        VStack(spacing: DS.Space.s16) {
            HStack {
                Spacer(minLength: 0)
                if let onClose {
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .accessibilityLabel(Text("Close"))
                    .help(Text("Close"))
                }
            }
            Spacer(minLength: 0)
            ZStack {
                Circle()
                    .fill(DS.Semantic.orbitAccent.opacity(0.12))
                    .frame(width: 56, height: 56)
                Image(systemName: status.state == .authorized ? "checkmark" : "lock.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DS.Semantic.orbitAccent)
                    .accessibilityHidden(true)
            }
            Text("Table Recognition")
                .font(DS.Typography.title)
            if status.state == .authorized {
                Text("Table automation is unlocked.")
                    .font(DS.Typography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                if let unlockView = registry.entry(for: .tableAutomation)?
                    .makeUnlockView(.tableAutomation)
                {
                    unlockView
                } else {
                    Text(verbatim: lockedMessage(for: status))
                        .font(DS.Typography.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(
                            Text(verbatim: lockedMessage(for: status))
                        )
                }
                Text(
                    verbatim: status.state == .unavailable
                        ? AppLocalization.string("Other local features continue to work normally.")
                        : AppLocalization.string(
                            "Table automation runs on this Mac and needs an active subscription."
                        )
                )
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let onClose {
                Button("Close") {
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.regular)
            }
        }
        .padding(DS.Space.s20)
        .frame(minWidth: 360, idealWidth: 420, minHeight: 260, idealHeight: 300)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Table Recognition"))
    }

    private func lockedMessage(for status: PlusCapabilityStatus) -> String {
        if let providerMessage = status.providerMessage, !providerMessage.isEmpty {
            return providerMessage
        }
        return AppLocalization.string(TableAutomationCopy.lockedMessageKey(for: status))
    }
}
