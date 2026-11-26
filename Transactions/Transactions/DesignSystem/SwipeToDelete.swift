import SwiftUI

/// Where a swipe settles: open (the delete button showing) or closed. A full swipe doesn't delete by itself; it's
/// money, and a deleted transaction can't be brought back, so deleting always takes a tap on the button.
nonisolated enum SwipeSettle {
    static let actionWidth: CGFloat = 88

    /// The row's offset while dragging: left only, a little resistance past the button.
    static func offset(translation: CGFloat, wasOpen: Bool) -> CGFloat {
        let raw = (wasOpen ? -actionWidth : 0) + translation
        guard raw < -actionWidth else { return min(0, raw) }
        return -actionWidth + (raw + actionWidth) * 0.3
    }

    /// Open when dragged (or flung) past half the button, closed otherwise.
    static func isOpen(offset: CGFloat, predictedEnd: CGFloat) -> Bool {
        min(offset, predictedEnd) < -actionWidth / 2
    }
}

/// Swipe left on a row to show a red "Ta bort" button, like Mail. Built for the transaction cards, which aren't a
/// `List` (so `swipeActions` isn't available). One row open at a time: `openID` is shared by the rows of a list.
/// A tap on an open row closes it. VoiceOver gets "Ta bort" as an action on the row.
struct SwipeToDelete<ID: Hashable, Content: View>: View {
    let id: ID
    @Binding var openID: ID?
    let onDelete: () -> Void
    @ViewBuilder var content: Content

    @State private var dragOffset: CGFloat?

    private var isOpen: Bool { openID == id }
    private var offset: CGFloat { dragOffset ?? (isOpen ? -SwipeSettle.actionWidth : 0) }

    var body: some View {
        ZStack(alignment: .trailing) {
            Button(role: .destructive) {
                openID = nil
                onDelete()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "trash")
                    Text("Ta bort").font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .frame(width: max(SwipeSettle.actionWidth, -offset))
                .frame(maxHeight: .infinity)
                .background(Color.red, in: .rect(cornerRadius: Theme.Radius.row))
            }
            .buttonStyle(.plain)
            .opacity(offset < 0 ? 1 : 0)
            .accessibilityHidden(true)

            content
                .background(Theme.Colors.surface)
                .offset(x: offset)
                .overlay {
                    // While open, a tap closes instead of opening the row.
                    if isOpen {
                        Color.clear
                            .contentShape(.rect)
                            .onTapGesture { close() }
                    }
                }
        }
        .clipped()
        .simultaneousGesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    // Only clearly sideways drags: vertical ones scroll the list.
                    guard dragOffset != nil || abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                    if openID != id, openID != nil { openID = nil }
                    dragOffset = SwipeSettle.offset(translation: value.translation.width, wasOpen: isOpen)
                }
                .onEnded { value in
                    guard let current = dragOffset else { return }
                    let predicted = SwipeSettle.offset(translation: value.predictedEndTranslation.width, wasOpen: isOpen)
                    withAnimation(.snappy) {
                        openID = SwipeSettle.isOpen(offset: current, predictedEnd: predicted) ? id : (isOpen ? nil : openID)
                        dragOffset = nil
                    }
                }
        )
        .animation(.snappy, value: isOpen)
        .sensoryFeedback(.impact(weight: .light), trigger: isOpen) { _, opened in opened }
        .accessibilityAction(named: Text("Ta bort"), onDelete)
    }

    private func close() {
        withAnimation(.snappy) { openID = nil }
    }
}
