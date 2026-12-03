import SwiftUI

/// Полноценный календарь месяца.
///
/// Открывается по нажатию на заголовок мини-календаря. Показывает сетку месяца
/// с точками занятий и позволяет перейти на любой день одним нажатием —
/// листать недели пальцем до нужной даты неудобно.
struct MonthCalendarSheet: View {
    let selectedDay: DayKey
    let dayTypes: [DayKey: [LessonType]]
    let overrides: UserOverrides
    let onSelect: (DayKey) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: DayKey

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    init(
        selectedDay: DayKey,
        dayTypes: [DayKey: [LessonType]],
        overrides: UserOverrides,
        onSelect: @escaping (DayKey) -> Void
    ) {
        self.selectedDay = selectedDay
        self.dayTypes = dayTypes
        self.overrides = overrides
        self.onSelect = onSelect
        _month = State(initialValue: selectedDay.startOfMonth)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                monthHeader
                weekdayHeader
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(cells, id: \.self) { cell in
                        cellView(cell)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .navigationTitle("calendar.month.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("common.today") {
                        choose(ScheduleClock.today())
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Шапка

    private var monthHeader: some View {
        HStack {
            Button {
                moveMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
            }
            .accessibilityLabel("a11y.previousMonth")
            .buttonStyle(.glass)

            Spacer()

            Text(monthTitle)
                .font(.headline)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy, value: month)

            Spacer()

            Button {
                moveMonth(1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
            }
            .accessibilityLabel("a11y.nextMonth")
            .buttonStyle(.glass)
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { weekday in
                Text(weekdaySymbol(weekday))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Сетка

    /// Ячейки сетки: пустые места до первого числа и после последнего,
    /// чтобы дни попадали в нужные колонки.
    private var cells: [DayKey?] {
        let first = month.startOfMonth
        let leading = first.isoWeekday() - 1
        let total = leading + month.daysInMonth
        let trailing = (7 - total % 7) % 7

        var result: [DayKey?] = Array(repeating: nil, count: leading)
        for offset in 0..<month.daysInMonth {
            result.append(first.adding(days: offset))
        }
        result.append(contentsOf: Array(repeating: nil, count: trailing))
        return result
    }

    @ViewBuilder
    private func cellView(_ cell: DayKey?) -> some View {
        if let day = cell {
            let isSelected = day == selectedDay
            let isToday = day == ScheduleClock.today()
            let types = dayTypes[day] ?? []

            Button {
                choose(day)
            } label: {
                VStack(spacing: 2) {
                    Text("\(day.day)")
                        .font(.subheadline.weight(isSelected || isToday ? .bold : .regular))
                        .foregroundStyle(isSelected ? Color(uiColor: .systemBackground) : .primary)
                        .frame(width: 34, height: 34)
                        .background {
                            if isSelected {
                                Circle().fill(Color.accentColor)
                            } else if isToday {
                                Circle()
                                    .fill(Color.accentColor.opacity(0.14))
                                    .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.5))
                            }
                        }

                    HStack(spacing: 2) {
                        ForEach(Array(types.prefix(5).enumerated()), id: \.offset) { _, type in
                            Circle()
                                .fill(TypePalette.color(
                                    for: type,
                                    overrides: overrides,
                                    scheme: colorScheme
                                ))
                                .frame(width: 4, height: 4)
                        }
                    }
                    .frame(height: 6)
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityLabel(for: day, count: types.count))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        } else {
            Color.clear.frame(height: 46)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Вспомогательное

    private func choose(_ day: DayKey) {
        onSelect(day)
        dismiss()
    }

    private func moveMonth(_ delta: Int) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            month = month.adding(months: delta)
        }
    }

    private var monthTitle: String {
        guard let date = month.date() else { return "" }
        let raw = date.formatted(.dateTime.month(.wide).year())
            .replacingOccurrences(of: "г.", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = raw.first else { return raw }
        return String(first).uppercased() + raw.dropFirst()
    }

    private func weekdaySymbol(_ isoWeekday: Int) -> String {
        let calendar = ScheduleClock.calendar
        let sunday = DayKey(year: 2023, month: 1, day: 1) // воскресенье
        let date = sunday.adding(days: isoWeekday % 7, calendar: calendar)
        let formatted = date.date(calendar: calendar)?
            .formatted(.dateTime.weekday(.abbreviated)) ?? ""
        return String(formatted.prefix(2))
    }

    private func accessibilityLabel(for day: DayKey, count: Int) -> String {
        let full = day.date()?.formatted(.dateTime.weekday(.wide).day().month(.wide))
            ?? day.description
        let lessons = String(format: String(localized: "a11y.lessons.count"), count)
        return "\(full), \(lessons)"
    }
}