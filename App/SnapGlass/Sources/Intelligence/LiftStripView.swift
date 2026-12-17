import AppKit
import SwiftUI

/// Closures owned by the workspace for the group strip.
struct LiftStripActions {
    let reuse: () -> Void
    let view: () -> Void
    let endGroup: () -> Void
    let hideStrip: () -> Void
    let removeNewest: () -> Void
    let exportFile: () -> Void
    let keepAlive: () -> Void
    let undoJoin: () -> Void
}

/// The temporary group's single row: count, 再摘同处, 查看, more, close.
///
/// It is an independent session from the screenshot shelf: hiding the shelf never hides it, and
/// closing it never clears the shelf.
struct LiftStripView: View {
    @ObservedObject var collection: LiftCollectionModel
    let collapsed: Bool
    let actions: LiftStripActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if collapsed {
                collapsedRow
            } else {
                fullRow
            }
        }
        .padding(.horizontal, collapsed ? DS.Space.s8 : DS.Space.s10)
        .padding(.vertical, DS.Space.s4)
        .background {
            RoundedRectangle(cornerRadius: DS.Corner.c12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.20), radius: 10, y: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Corner.c12, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
        .contextMenu { overflowMenu }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Temporary Group"))
        .accessibilityValue(Text("\(collection.count) items"))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: collection.phase)
    }

    private var fullRow: some View {
        VStack(spacing: 2) {
            HStack(spacing: DS.Space.s6) {
                Text("\(collection.count)")
                    .font(.system(size: DS.Typography.t12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("items")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                Text("·")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.tertiary)

                Button(action: actions.reuse) {
                    Text("Reuse Area")
                        .font(DS.Typography.label)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                }
                .buttonStyle(.borderedProminent)
                .tint(DS.Semantic.orbitAccent)
                .controlSize(.small)
                .disabled(!collection.canReuse)
                .help(Text("Frame the same area on the next page"))

                Spacer(minLength: 0)

                Button(action: actions.view) {
                    Text("View")
                        .font(DS.Typography.label)
                        .frame(height: 22)
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text("Review the whole group"))

                Menu {
                    overflowMenu
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(Text("Group Actions"))

                Button(action: actions.endGroup) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text("End Group"))
                .accessibilityLabel(Text("End Group"))
            }
            .frame(height: 22)

            captionRow
                .frame(height: 12)
        }
    }

    @ViewBuilder
    private var captionRow: some View {
        if collection.undoMemberID != nil {
            HStack(spacing: DS.Space.s4) {
                Text("Added")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Button(action: actions.undoJoin) {
                    Text("Undo")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(DS.Semantic.orbitAccent)
                Spacer(minLength: 0)
            }
        } else if let failureKey = collection.failureMessageKey {
            HStack(spacing: DS.Space.s4) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 8, weight: .semibold))
                Text(LocalizedStringKey(failureKey))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 10))
            .foregroundStyle(Color(nsColor: .systemOrange))
        } else if let feedbackKey = collection.feedbackKey {
            HStack(spacing: DS.Space.s4) {
                Text(LocalizedStringKey(feedbackKey))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        } else if collection.phase == .expiringSoon {
            HStack(spacing: DS.Space.s4) {
                Text("Clears soon")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Button(action: actions.keepAlive) {
                    Text("Keep")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(DS.Semantic.orbitAccent)
                Spacer(minLength: 0)
            }
        } else if collection.hasMissingMember {
            HStack(spacing: DS.Space.s4) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 8, weight: .semibold))
                Text("Some items are no longer available")
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        } else {
            Spacer(minLength: 0)
        }
    }

    private var collapsedRow: some View {
        HStack(spacing: DS.Space.s6) {
            Text("\(collection.count)")
                .font(.system(size: DS.Typography.t12, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text("items")
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(action: actions.view) {
                Text("View")
                    .font(DS.Typography.captionStrong)
                    .frame(height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var overflowMenu: some View {
        Button(action: actions.reuse) {
            Label("Reuse Area", systemImage: "viewfinder")
        }
        .disabled(!collection.canReuse)

        Button(action: actions.exportFile) {
            Label("Export File…", systemImage: "square.and.arrow.down")
        }
        .disabled(collection.isEmpty)

        Button(action: actions.removeNewest) {
            Label("Remove Last Item", systemImage: "minus.circle")
        }
        .disabled(collection.isEmpty)

        Divider()

        Button(action: actions.hideStrip) {
            Label("Hide Group Bar", systemImage: "eye.slash")
        }

        Button(role: .destructive, action: actions.endGroup) {
            Label("End Group…", systemImage: "trash")
        }
    }
}
