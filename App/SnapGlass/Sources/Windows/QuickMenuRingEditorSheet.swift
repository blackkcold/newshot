import AppKit
import CoreGraphics
import SharedKit
import SwiftUI

/// Spacious ring editor presented from the Quick Menu settings card.
///
/// The ring is the primary control: visible actions sit in top-clockwise slots
/// and can be dragged into one another with insertion semantics. Hidden actions
/// live in the side panel; dragging across the visible/hidden boundary swaps the
/// two actions, so the item count never changes. Every drag is previewed only in
/// memory and committed once when the pointer is released over a valid target.
struct QuickMenuRingEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let size: FogMenuSize
    @StateObject private var model: QuickMenuRingOrderModel
    @State private var selectedAction: FogMenuActionID?
    @State private var ringMetrics = QuickMenuRingStageMetrics.empty
    @State private var hiddenRowFrames: [Int: CGRect] = [:]
    /// Row frames captured when a drag starts; previews reorder rows, so targets
    /// must keep using the original slots to avoid oscillating under the pointer.
    @State private var dragBaseHiddenFrames: [Int: CGRect] = [:]
    /// Set when Escape or Undo cancels a drag; the gesture keeps delivering
    /// movement until mouse-up, so the preview must stay cancelled until then.
    @State private var isDragCancelled = false

    static let coordinateSpaceName = "quick-menu-order-editor"

    init(configuration: Binding<FogMenuConfiguration>, size: FogMenuSize) {
        self.size = size
        let model = QuickMenuRingOrderModel(configuration: configuration.wrappedValue)
        model.onConfigurationChange = { newConfiguration in
            configuration.wrappedValue = newConfiguration
        }
        _model = StateObject(wrappedValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            editor
            Divider()
            footer
        }
        .frame(minWidth: 540, idealWidth: 780, minHeight: 480, idealHeight: 620)
        .background(Color(nsColor: .windowBackgroundColor))
        .coordinateSpace(name: Self.coordinateSpaceName)
        .overlay { dragGhost }
        .onPreferenceChange(QuickMenuRingStagePreferenceKey.self) { metrics in
            ringMetrics = metrics
        }
        .onPreferenceChange(QuickMenuHiddenRowFramesPreferenceKey.self) { frames in
            hiddenRowFrames = frames
        }
        .onAppear {
            if selectedAction == nil {
                selectedAction = model.visibleEntries.first?.action
            }
        }
        .onExitCommand {
            if model.isDragging {
                cancelActiveDrag()
            } else {
                dismiss()
            }
        }
    }

    // MARK: - Header and footer

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Quick Menu Order")
                    .font(.title2.weight(.semibold))
                Text("Drag actions around the ring. Drop one on a slot to take that position.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Button("Undo") {
                if model.isDragging {
                    cancelActiveDrag()
                } else {
                    model.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!model.canUndo)

            Button("Done") {
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var footer: some View {
        Text("Changes are saved when you drop an action. Press Escape to cancel a drag.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Editor

    private var editor: some View {
        GeometryReader { proxy in
            let hiddenWidth = min(300, max(210, proxy.size.width * 0.34))
            let isCompact = proxy.size.width < 660

            HStack(alignment: .top, spacing: 18) {
                ringPanel(compact: isCompact)
                Divider()
                hiddenPanel
                    .frame(width: hiddenWidth)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .simultaneousGesture(editorDragGesture)
    }

    private func ringPanel(compact: Bool) -> some View {
        VStack(spacing: 12) {
            GeometryReader { proxy in
                let side = max(1, min(proxy.size.width, proxy.size.height))
                ringStage(side: side)
            }
            .frame(minHeight: 220)

            selectionBar(compact: compact)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func ringStage(side: CGFloat) -> some View {
        let geometry = QuickMenuRingGeometry(
            diameter: side,
            itemCount: model.itemCount,
            size: size
        )

        return ZStack {
            Circle()
                .fill(Color.primary.opacity(0.035))
                .frame(width: side * 0.96, height: side * 0.96)

            if let slot = activeRingSlot, geometry.slots.indices.contains(slot) {
                Circle()
                    .strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 2)
                    .frame(
                        width: geometry.style.itemSize * 1.5,
                        height: geometry.style.itemSize * 1.5
                    )
                    .position(geometry.slots[slot].center)
                    .allowsHitTesting(false)
            }

            ForEach(model.visibleEntries) { entry in
                if geometry.slots.indices.contains(entry.index) {
                    QuickMenuRingSlotView(
                        action: entry.action,
                        position: entry.index + 1,
                        itemCount: model.itemCount,
                        style: geometry.style,
                        isSelected: selectedAction == entry.action,
                        isDragging: model.draggedAction == entry.action,
                        onSelect: {
                            selectedAction = entry.action
                        },
                        onMove: { position in
                            move(entry.action, toPosition: position)
                        }
                    )
                    .position(geometry.slots[entry.index].center)
                }
            }

            centerLabel(side: side)
        }
        .frame(width: side, height: side)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: QuickMenuRingStagePreferenceKey.self,
                    value: QuickMenuRingStageMetrics(
                        frame: proxy.frame(in: .named(Self.coordinateSpaceName)),
                        diameter: side
                    )
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.displayOrder)
    }

    private var hiddenPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hidden Actions")
                .font(.headline)

            Text("Dragging between the ring and Hidden swaps the two actions.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Drag within Hidden to reorder.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.hiddenEntries.isEmpty {
                Text("No hidden actions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                Spacer(minLength: 0)
            } else {
                ViewThatFits(in: .vertical) {
                    hiddenRows
                    ScrollView {
                        hiddenRows
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var hiddenRows: some View {
        VStack(spacing: 6) {
            ForEach(model.hiddenEntries) { entry in
                QuickMenuHiddenRowView(
                    entry: entry,
                    totalCount: model.configuration.order.count,
                    isSelected: selectedAction == entry.action,
                    isDragging: model.draggedAction == entry.action,
                    isDropTarget: activeHiddenIndex == entry.index,
                    onSelect: {
                        selectedAction = entry.action
                    },
                    onMove: { position in
                        move(entry.action, toPosition: position)
                    }
                )
            }
        }
        .padding(.bottom, 2)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.displayOrder)
    }

    @ViewBuilder
    private func centerLabel(side: CGFloat) -> some View {
        if let action = selectedAction, model.orderIndex(of: action) != nil {
            VStack(spacing: 3) {
                Text(LocalizedStringKey(action.localizationKey))
                    .font(.headline)
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: positionDescription(for: action))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(width: side * 0.42)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: - Drag

    private var activeRingSlot: Int? {
        guard let target = model.drag?.target else { return nil }
        if case let .ringSlot(index) = target {
            return index
        }
        return nil
    }

    private var activeHiddenIndex: Int? {
        guard let target = model.drag?.target else { return nil }
        if case let .hiddenItem(index) = target {
            return index
        }
        return nil
    }

    private func dragChanged(location: CGPoint, startLocation: CGPoint) {
        guard !isDragCancelled else { return }
        if !model.isDragging {
            dragBaseHiddenFrames = hiddenRowFrames
            guard let origin = dropTarget(at: startLocation),
                let draggedAction = action(at: origin)
            else { return }
            selectedAction = draggedAction
            model.beginDrag(action: draggedAction, origin: origin, location: location)
        }
        model.updateDrag(location: location, target: dropTarget(at: location))
    }

    private func dragEnded(location: CGPoint) {
        isDragCancelled = false
        guard model.isDragging else { return }
        model.endDrag(target: dropTarget(at: location))
    }

    private var editorDragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.coordinateSpaceName))
            .onChanged { value in
                dragChanged(location: value.location, startLocation: value.startLocation)
            }
            .onEnded { value in
                dragEnded(location: value.location)
            }
    }

    /// Cancels the active drag and keeps it cancelled until the pointer is released.
    private func cancelActiveDrag() {
        if model.isDragging {
            isDragCancelled = true
        }
        model.cancelDrag()
    }

    private func action(at target: QuickMenuOrderTarget) -> FogMenuActionID? {
        let order = model.configuration.order
        let index = target.orderIndex
        guard order.indices.contains(index) else { return nil }
        return order[index]
    }

    private func dropTarget(at location: CGPoint) -> QuickMenuOrderTarget? {
        if ringMetrics.diameter > 0 {
            let geometry = QuickMenuRingGeometry(
                diameter: ringMetrics.diameter,
                itemCount: model.itemCount,
                size: size
            )
            let localPoint = CGPoint(
                x: location.x - ringMetrics.frame.minX,
                y: location.y - ringMetrics.frame.minY
            )
            if let slot = FogMenuLayout.highlightedIndex(
                at: localPoint,
                center: geometry.center,
                count: model.itemCount,
                style: geometry.style
            ) {
                return .ringSlot(slot)
            }
        }

        let hiddenFrames = model.isDragging ? dragBaseHiddenFrames : hiddenRowFrames
        for (index, frame) in hiddenFrames where frame.contains(location) {
            return .hiddenItem(index)
        }
        return nil
    }

    private var dragGhost: some View {
        Group {
            if let activeDrag = model.drag {
                ZStack {
                    Circle()
                        .fill(Color(nsColor: .controlBackgroundColor))
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    Image(systemName: activeDrag.action.systemImageName)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
                .frame(width: 42, height: 42)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                .position(activeDrag.location)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Actions

    private func move(_ action: FogMenuActionID, toPosition position: Int) {
        guard !model.isDragging else { return }
        selectedAction = action
        model.move(action, toPosition: position)
    }

    private func currentPosition(of action: FogMenuActionID) -> Int {
        (model.displayOrder.firstIndex(of: action) ?? 0) + 1
    }

    private func positionDescription(for action: FogMenuActionID) -> String {
        guard let index = model.displayOrder.firstIndex(of: action) else { return "" }
        if index < model.itemCount {
            return AppLocalization.string("Position %d of %d", index + 1, model.itemCount)
        }
        return AppLocalization.string("Hidden")
    }
}

// MARK: - Selection bar

extension QuickMenuRingEditorSheet {
    @ViewBuilder
    private func selectionBar(compact: Bool) -> some View {
        if let action = selectedAction {
            Group {
                if compact {
                    VStack(alignment: .leading, spacing: 8) {
                        selectionSummary(for: action)
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            positionMenu(for: action)
                        }
                    }
                } else {
                    HStack(spacing: 10) {
                        selectionSummary(for: action)
                        Spacer(minLength: 8)
                        positionMenu(for: action)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func selectionSummary(for action: FogMenuActionID) -> some View {
        HStack(spacing: 10) {
            Image(systemName: action.systemImageName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18)

            Text(LocalizedStringKey(action.localizationKey))
                .font(.body)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Text(verbatim: positionDescription(for: action))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func positionMenu(for action: FogMenuActionID) -> some View {
        Menu {
            QuickMenuPositionButtons(
                currentPosition: currentPosition(of: action),
                onMove: { position in
                    move(action, toPosition: position)
                }
            )
        } label: {
            Label("Move to Position", systemImage: "arrow.up.arrow.down")
        }
        .fixedSize()
        .disabled(model.isDragging)
    }
}

// MARK: - Ring slot

private struct QuickMenuRingSlotView: View {
    let action: FogMenuActionID
    let position: Int
    let itemCount: Int
    let style: FogMenuVisualStyle
    let isSelected: Bool
    let isDragging: Bool
    let onSelect: () -> Void
    let onMove: (Int) -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            QuickMenuRingItemLabel(
                action: action,
                position: position,
                itemSize: style.itemSize,
                iconPointSize: style.iconPointSize,
                dimmed: isDragging
            )
            .frame(width: style.hitSize, height: style.hitSize)
            .contentShape(Circle())
            .background {
                Circle()
                    .fill(Color.accentColor.opacity(isHovering || isSelected ? 0.08 : 0))
                    .frame(width: style.itemSize * 1.45, height: style.itemSize * 1.45)
            }
            .overlay {
                if isSelected {
                    Circle()
                        .strokeBorder(Color.accentColor.opacity(0.85), lineWidth: 1.5)
                        .frame(width: style.itemSize * 1.25, height: style.itemSize * 1.25)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help(Text(LocalizedStringKey(action.localizationKey)))
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
        .accessibilityHint(Text("Drag to reorder, or use Move to Position."))
        .contextMenu {
            Menu("Move to Position") {
                QuickMenuPositionButtons(
                    currentPosition: position,
                    onMove: onMove
                )
            }
        }
    }

    private var accessibilityLabel: String {
        let name = AppLocalization.string(action.localizationKey)
        return AppLocalization.string("%@, position %d of %d", name, position, itemCount)
    }
}

// MARK: - Hidden row

private struct QuickMenuHiddenRowView: View {
    let entry: QuickMenuOrderEntry
    let totalCount: Int
    let isSelected: Bool
    let isDragging: Bool
    let isDropTarget: Bool
    let onSelect: () -> Void
    let onMove: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            selectionButton
            positionMenu
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(backgroundFill)
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.2)
            }
        }
        .opacity(isDragging ? 0.35 : 1)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: QuickMenuHiddenRowFramesPreferenceKey.self,
                    value: [
                        entry.index: proxy.frame(
                            in: .named(QuickMenuRingEditorSheet.coordinateSpaceName)
                        )
                    ]
                )
            }
        }
        .contextMenu {
            Menu("Move to Position") {
                QuickMenuPositionButtons(
                    currentPosition: entry.index + 1,
                    onMove: onMove
                )
            }
        }
    }

    private var selectionButton: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                Text(verbatim: "\(entry.index + 1)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)

                Image(systemName: entry.action.systemImageName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 18)

                Text(LocalizedStringKey(entry.action.localizationKey))
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)

                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(Text(LocalizedStringKey(entry.action.localizationKey)))
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
        .accessibilityValue(Text("Hidden"))
        .accessibilityHint(Text("Drag to reorder, or use Move to Position."))
    }

    private var positionMenu: some View {
        Menu {
            QuickMenuPositionButtons(
                currentPosition: entry.index + 1,
                onMove: onMove
            )
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(isDragging)
        .help(Text("Move to Position"))
        .accessibilityLabel(Text("Move to Position"))
    }

    private var backgroundFill: Color {
        if isDropTarget { return Color.accentColor.opacity(0.16) }
        if isSelected { return Color.accentColor.opacity(0.08) }
        return Color.primary.opacity(0.04)
    }

    private var accessibilityLabel: String {
        let name = AppLocalization.string(entry.action.localizationKey)
        return AppLocalization.string("%@, position %d of %d", name, entry.index + 1, totalCount)
    }
}

// MARK: - Position menu

private struct QuickMenuPositionButtons: View {
    let currentPosition: Int
    let onMove: (Int) -> Void

    var body: some View {
        ForEach(1...FogMenuConfiguration.maximumItemCount, id: \.self) { position in
            Button {
                onMove(position - 1)
            } label: {
                HStack(spacing: 8) {
                    Text(verbatim: "\(position)")
                    if position == currentPosition {
                        Spacer(minLength: 8)
                        Image(systemName: "checkmark")
                    }
                }
            }
            .disabled(position == currentPosition)
            .accessibilityLabel(Text(verbatim: AppLocalization.string("Position %d", position)))
        }
    }
}

// MARK: - Geometry preferences

struct QuickMenuRingStageMetrics: Equatable {
    var frame: CGRect = .zero
    var diameter: CGFloat = 0

    static let empty = QuickMenuRingStageMetrics()
}

private struct QuickMenuRingStagePreferenceKey: PreferenceKey {
    static var defaultValue: QuickMenuRingStageMetrics { .empty }

    static func reduce(
        value: inout QuickMenuRingStageMetrics,
        nextValue: () -> QuickMenuRingStageMetrics
    ) {
        let next = nextValue()
        if next.diameter > 0 {
            value = next
        }
    }
}

private struct QuickMenuHiddenRowFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [Int: CGRect] { [:] }

    static func reduce(
        value: inout [Int: CGRect],
        nextValue: () -> [Int: CGRect]
    ) {
        value.merge(nextValue()) { _, newValue in newValue }
    }
}
