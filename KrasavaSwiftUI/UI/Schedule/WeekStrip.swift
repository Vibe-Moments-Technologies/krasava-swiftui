import SwiftUI
import UIKit

/// Мини-календарь: неделя (или две) с точками занятий.
///
/// Недели листаются свайпом — как в системном календаре. Стрелки остались как
/// дополнительный способ: ими удобно целиться на одну неделю, а свайпом
/// быстрее пролистать месяц.
struct WeekStrip: View {
    let selectedDay: DayKey
    let calculator: WeekCalculator
    let dayTypes: [DayKey: [LessonType]]
    let overrides: UserOverrides
    let twoWeeks: Bool
    let onSelect: (DayKey) -> Void
    /// Открыть полноценный календарь месяца по нажатию на заголовок.
    let onOpenMonth: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var anchorMonday: DayKey?
    @State private var page = 1
    /// Свайп календаря уже изменил день — не отвечаем на него анимацией.
    @State private var isInternalChange = false
    @State private var recenterTask: Task<Void, Never>?

    /// Размеры, которые должны расти вместе с текстом по Dynamic Type.
    @ScaledMetric(relativeTo: .caption) private var dayCircle: CGFloat = 28
    @ScaledMetric(relativeTo: .caption) private var dotSize: CGFloat = 4.5

    private var today: DayKey { ScheduleClock.today() }
    private var selectedMonday: DayKey { selectedDay.mondayOfWeek() }
    private var weekNumber: Int { calculator.weekNumber(for: selectedDay) }

    var body: some View {
        VStack(spacing: 6) {
            header
            weekPager
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        // Стеклянная подложка календаря: он лежит поверх ленты, но управляет
        // ею, поэтому управляющий слой здесь уместен.
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    // MARK: - Заголовок

    private var header: some View {
        HStack(spacing: 4) {
            arrowButton(systemImage: "chevron.left", label: "a11y.previousWeek") { shift(weeks: -1) }

            Spacer(minLength: 0)

            // Заголовок — кнопка: по нажатию открывается календарь месяца.
            // Раньше клик по «Ноябрь 2026 · Неделя 14» ничего не делал.
            Button(action: onOpenMonth) {
                HStack(spacing: 6) {
                    Text(monthTitle)
                        .font(.subheadline.weight(.semibold))
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(verbatim: Labels.week(weekNumber))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    // Шеврон вместо иконки календаря: он читается как
                    // «здесь можно раскрыть», а не как украшение.
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("a11y.openMonth")

            Spacer(minLength: 0)

            // Место под «Сегодня» зарезервировано всегда: раньше кнопка
            // появлялась и исчезала, из-за чего заголовок дёргался в сторону
            // при каждом перелистывании недели.
            Button("common.today") { onSelect(today) }
                .font(.caption.weight(.semibold))
                .buttonStyle(.glass)
                .frame(width: 70)
                .opacity(isCurrentWeek ? 0 : 1)
                .disabled(isCurrentWeek)
                .accessibilityHidden(isCurrentWeek)
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isCurrentWeek)

            arrowButton(systemImage: "chevron.right", label: "a11y.nextWeek") { shift(weeks: 1) }
        }
    }

    /// Стрелки намеренно лёгкие: в шапке календаря уже есть стеклянная
    /// подложка, и тяжёлые стеклянные кнопки внутри неё читались как
    /// отдельные панели, перегружая верх экрана.
    private func arrowButton(
        systemImage: String,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .contentShape(.rect)
        }
        .accessibilityLabel(label)
        .buttonStyle(.plain)
    }

    // MARK: - Лента недель

    /// Системный пейджер вместо вложенного `ScrollView`: свайп по неделям
    /// больше не конкурирует с вертикальным списком пар ниже.
    private var weekPager: some View {
        let anchor = anchorMonday ?? selectedMonday

        return TabView(selection: $page) {
            weekPage(startingAt: anchor.adding(days: -7)).tag(0)
            weekPage(startingAt: anchor).tag(1)
            weekPage(startingAt: anchor.adding(days: 7)).tag(2)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // При крупном тексте строка дней становится выше — даём ей место.
        .frame(height: (twoWeeks ? 124 : 62) + (dynamicTypeSize.isAccessibilitySize ? 24 : 0))
        .onAppear {
            anchorMonday = selectedMonday
        }
        .onChange(of: page) { oldPage, newPage in
            guard newPage != 1, !isInternalChange else { return }
            isInternalChange = true
            scheduleRecenter(step: (newPage > oldPage ? 1 : -1) * 7)
        }
        .onChange(of: selectedMonday) { oldMonday, newMonday in
            // Только внешний выбор (тап по дню/месяцу или свайп ленты).
            guard !isInternalChange, newMonday != anchorMonday else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                page = newMonday > oldMonday ? 2 : 0
            }
        }
        .onDisappear { recenterTask?.cancel() }
    }

    private func weekPage(startingAt monday: DayKey) -> some View {
        VStack(spacing: 6) {
            weekRow(startingAt: monday)
            if twoWeeks {
                weekRow(startingAt: monday.adding(days: 7))
            }
        }
    }

    private func scheduleRecenter(step: Int) {
        recenterTask?.cancel()
        recenterTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 320))
            guard !Task.isCancelled else { return }

            let oldAnchor = anchorMonday ?? selectedMonday
            let newMonday = oldAnchor.adding(days: step)
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                anchorMonday = newMonday
                // Свайп меняет неделю, но сохраняет день недели.
                onSelect(newMonday.adding(days: selectedDay.isoWeekday() - 1))
                page = 1
                isInternalChange = false
            }
            recenterTask = nil
        }
    }

    private func weekRow(startingAt first: DayKey) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { offset in
                dayCell(first.adding(days: offset))
            }
        }
    }

    private func dayCell(_ day: DayKey) -> some View {
        let isSelected = day == selectedDay
        let isToday = day == today
        let types = dayTypes[day] ?? []

        return Button {
            onSelect(day)
        } label: {
            VStack(spacing: 3) {
                Text(weekdayName(day))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isSelected || isToday ? Color.accentColor : .secondary)

                Text("\(day.day)")
                    .font(.subheadline.weight(isSelected || isToday ? .bold : .semibold))
                    .foregroundStyle(dayNumberColor(isSelected: isSelected, isToday: isToday))
                    .frame(width: dayCircle, height: dayCircle)
                    .background {
                        if isSelected {
                            Circle().fill(Color.accentColor)
                        } else if isToday {
                            Circle()
                                .fill(Color.accentColor.opacity(0.14))
                                .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.5))
                        }
                    }

                dots(for: types)
                    .frame(height: 12)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Одна ячейка дня — один доступный элемент. Без этого VoiceOver
        // проходит по каждому кружку-точке отдельно, и на неделе получается
        // десятки бессмысленных остановок.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(for: day))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func accessibilityLabel(for day: DayKey) -> String {
        guard let date = day.date() else { return "\(day.day)" }
        let full = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let count = dayTypes[day]?.count ?? 0
        let lessons = String(localized: "a11y.lessons.count")
        return "\(full), \(String(format: lessons, count))"
    }

    /// Цвет числа в выбранном дне.
    ///
    /// Не `.white`: в тёмной схеме акцент светлый, и белый текст на нём терял
    /// контраст. Системный фон даёт правильный цвет в обеих схемах — белый
    /// текст на тёмном акценте и чёрный на светлом.
    private func dayNumberColor(isSelected: Bool, isToday: Bool) -> Color {
        if isSelected { return Color(uiColor: .systemBackground) }
        if isToday { return .accentColor }
        return .primary
    }

    /// До пяти точек в строке, остальное — во второй.
    private func dots(for types: [LessonType]) -> some View {
        let firstRow = Array(types.prefix(5))
        let secondRow = Array(types.dropFirst(5).prefix(5))

        return VStack(spacing: 2) {
            if !firstRow.isEmpty { dotRow(firstRow) }
            if !secondRow.isEmpty { dotRow(secondRow) }
        }
        // Точки — декоративная кодировка типов; число занятий озвучивает
        // ячейка дня через accessibilityLabel.
        .accessibilityHidden(true)
    }

    private func dotRow(_ types: [LessonType]) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(types.enumerated()), id: \.offset) { _, type in
                Circle()
                    .fill(TypePalette.color(for: type, overrides: overrides, scheme: colorScheme))
                    .frame(width: dotSize, height: dotSize)
            }
        }
    }

    private var isCurrentWeek: Bool {
        today.mondayOfWeek() == selectedMonday
    }

    /// «Октябрь 2026».
    ///
    /// Системный формат для русского добавляет «г.» и оставляет месяц в
    /// нижнем регистре («октябрь 2026 г.») — в заголовке календаря это
    /// выглядит как техническая подпись, а не как название месяца.
    private var monthTitle: String {
        guard let date = selectedMonday.date() else { return "" }
        let raw = date.formatted(.dateTime.month(.wide).year())
            .replacingOccurrences(of: "г.", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = raw.first else { return raw }
        return String(first).uppercased() + raw.dropFirst()
    }

    private func weekdayName(_ day: DayKey) -> String {
        guard let date = day.date() else { return "" }
        // Двухбуквенная подпись («Пн») без собственного словаря дней недели:
        // берём узкий локализованный формат и обрезаем.
        let formatted = date.formatted(.dateTime.weekday(.abbreviated))
        return String(formatted.prefix(2))
    }

    private func shift(weeks: Int) {
        // Через ту же анимацию страницы, что и у свайпа: стрелки больше не
        // дёргают календарь мгновенно.
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            page = weeks < 0 ? 0 : 2
        }
    }
}