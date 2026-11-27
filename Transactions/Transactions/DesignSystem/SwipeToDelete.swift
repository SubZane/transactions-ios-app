import SwiftUI
import UIKit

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
    /// `false` for a row the user may not delete: it doesn't swipe at all.
    var isEnabled = true
    let onDelete: () -> Void
    @ViewBuilder var content: Content

    @State private var dragOffset: CGFloat?

    private var isOpen: Bool { openID == id }
    private var offset: CGFloat { dragOffset ?? (isOpen ? -SwipeSettle.actionWidth : 0) }

    var body: some View {
        if isEnabled { swipeable } else { content }
    }

    private var swipeable: some View {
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
        // A UIKit pan, not a SwiftUI DragGesture: only it can make the scroll view wait for it and cancel the row's
        // tap. So a vertical drag scrolls, and a swipe never opens the row as well.
        .gesture(HorizontalPan(
            onChanged: { translation in
                if openID != id, openID != nil { openID = nil }
                dragOffset = SwipeSettle.offset(translation: translation, wasOpen: isOpen)
            },
            onEnded: { translation, predictedTranslation in
                guard let current = dragOffset else { return }
                let predicted = SwipeSettle.offset(translation: predictedTranslation, wasOpen: isOpen)
                withAnimation(.snappy) {
                    openID = SwipeSettle.isOpen(offset: current, predictedEnd: predicted) ? id : (isOpen ? nil : openID)
                    dragOffset = nil
                }
            }
        ))
        .animation(.snappy, value: isOpen)
        .sensoryFeedback(.impact(weight: .light), trigger: isOpen) { _, opened in opened }
        .accessibilityAction(named: Text("Ta bort"), onDelete)
    }

    private func close() {
        withAnimation(.snappy) { openID = nil }
    }
}

/// A pan that only begins for a clearly sideways drag. The scroll view's own pan waits for it to fail, so vertical
/// drags still scroll; once it begins it cancels the touches below it (the row's tap).
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let onChanged: (CGFloat) -> Void
    /// The translation, and where a fling would carry it.
    let onEnded: (CGFloat, CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .changed:
            onChanged(translation)
        case .ended, .cancelled, .failed:
            onEnded(translation, translation + recognizer.velocity(in: recognizer.view).x * 0.2)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 1.5
        }

        /// The scroll view's pan waits until this one has failed (a vertical drag fails it at once).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer.view is UIScrollView
        }
    }
}
