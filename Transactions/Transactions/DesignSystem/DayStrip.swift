import SwiftUI

/// The concept's day strip (docs/DESIGN.md, chapter 3): the last weeks as a scrolling row, today at the end, the
/// selected day in a wheat tile. Made for the dark green pinned bar. Tapping a day shows only that day; tapping it again shows every day. A dot marks
/// days that have transactions.
struct DayStrip: View {
    @Binding var selection: Day?
    /// Days with at least one transaction, and how many.
    let counts: [Day: Int]
    var today: Day = .today
    var numberOfDays = 56

    /// Enough days to reach back to `oldest` (the oldest transaction), at least eight weeks and at most two years.
    /// The strip is lazy, so a long one costs nothing until it's scrolled.
    static func numberOfDays(reaching oldest: Day?, today: Day = .today) -> Int {
        guard let oldest, let from = oldest.date(), let to = today.date(),
              let days = Calendar.current.dateComponents([.day], from: from, to: to).day else { return 56 }
        return min(max(days + 1, 56), 730)
    }

    @Environment(\.locale) private var locale

    private var days: [Day] {
        guard let end = today.date() else { return [today] }
        return (0..<numberOfDays).reversed().compactMap { offset in
            Calendar.current.date(byAdding: .day, value: -offset, to: end).map { Day($0) }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Spacing.xs) {
                    ForEach(days, id: \.self) { day in
                        dayButton(day)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .defaultScrollAnchor(.trailing)
            .onAppear { proxy.scrollTo(selection ?? today, anchor: .trailing) }
        }
        .frame(height: 64)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func dayButton(_ day: Day) -> some View {
        let isSelected = selection == day
        let isToday = day == today
        let count = counts[day] ?? 0
        let date = day.date() ?? .now
        return Button {
            selection = isSelected ? nil : day
        } label: {
            VStack(spacing: 2) {
                Text(date.formatted(Date.FormatStyle(locale: locale).weekday(.abbreviated)))
                    .font(.caption2)
                    .textCase(.uppercase)
                    .foregroundStyle(isSelected ? Theme.Colors.brandDeep.opacity(0.8) : .white.opacity(0.7))
                Text("\(day.day)")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Theme.Colors.brandDeep : .white)
                Circle()
                    .fill(isSelected ? Theme.Colors.brandDeep : .white)
                    .frame(width: 5, height: 5)
                    .opacity(count > 0 ? 1 : 0)
            }
            .frame(width: 44, height: 60)
            .background {
                RoundedRectangle(cornerRadius: Theme.Radius.row)
                    .fill(isSelected ? AnyShapeStyle(Theme.Colors.wheat) : AnyShapeStyle(.white.opacity(0.12)))
            }
            .overlay {
                if isToday && !isSelected {
                    RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(.white.opacity(0.6))
                }
            }
        }
        .buttonStyle(.plain)
        .id(day)
        .accessibilityLabel(Text(accessibilityText(date: date, count: count, isToday: isToday)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? Text("Visar alla dagar igen") : Text("Visar bara den dagen"))
    }

    private func accessibilityText(date: Date, count: Int, isToday: Bool) -> String {
        let name = date.formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide))
        let prefix = isToday ? String(localized: "Idag, ") : ""
        return prefix + name + ", " + String(localized: "\(count) transaktioner")
    }
}

#Preview {
    @Previewable @State var selection: Day?
    DayStrip(selection: $selection, counts: [.today: 2])
        .padding()
        .background(Theme.Colors.background)
}
