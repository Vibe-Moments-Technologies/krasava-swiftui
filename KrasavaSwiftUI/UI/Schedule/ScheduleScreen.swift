import SwiftUI
import UIKit

/// Корневое представление: либо расписание, либо приглашение его добавить.
struct RootView: View {
    @Environment(ScheduleStore.self) private var store

    var body: some View {
        #if DEBUG
        // CI снимает конкретные экраны: так их видно без ручной навигации.
        if ScreenshotHarness.isEnabled, ScreenshotHarness.screen != "schedule" {
            harnessScreen(ScreenshotHarness.screen)
        } else if store.hasSchedule {
            ScheduleScreen()
        } else {
            EmptyScheduleView()
        }
        #else
        if store.hasSchedule {
            ScheduleScreen()
        } else {
            EmptyScheduleView()
        }
        #endif
    }

    #if DEBUG
    @ViewBuilder
    private func harnessScreen(_ screen: String) -> some View {
        switch screen {
        case "settings":
            SettingsSheet()
        case "about":
            NavigationStack { AboutView() }
        case "lesson":
            NavigationStack {
                if let lesson = store.allLessons.first {
                    LessonDetailView(lesson: lesson)
                } else {
                    Text(verbatim: "no data")
                }
            }
        default:
            ScheduleScreen()
        }
    }
    #endif
}

/// Состояние «расписание не выбрано».
struct EmptyScheduleView: View {
    @Environment(ScheduleStore.self) private var store
    @State private var showSearch = false

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label {
                    Text("empty.title")
                } icon: {
                    Image(systemName: "calendar.badge.plus")
                }
            } description: {
                Text("empty.description")
            } actions: {
                Button("empty.add") { showSearch = true }
                    .buttonStyle(.glassProminent)
            }
            .navigationTitle("app.title")
            .sheet(isPresented: $showSearch) {
                SearchSheet { target in
                    showSearch = false
                    Task { await store.addTarget(target) }
                }
            }
        }
    }
}

/// Основной экран: стеклянная шапка с выбором расписания, мини-календарь и лента.
struct ScheduleScreen: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(Preferences.self) private var preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showSearch = false
    @State private var showSettings = false
    @State private var showChanges = false
    @State private var showMonth = false
    /// Для морфинга стеклянных форм кнопок в шапке.
    @Namespace private var glassNamespace

    var body: some View {
        @Bindable var store = store

        NavigationStack {
            VStack(spacing: 0) {
                header

                if !preferences.calendarCollapsed {
                    WeekStrip(
                        selectedDay: store.selectedDay,
                        calculator: store.weekCalculator,
                        dayTypes: store.dayTypes,
                        overrides: store.overrides,
                        twoWeeks: preferences.calendarTwoWeeks,
                        onSelect: { store.selectedDay = $0 },
                        onOpenMonth: { showMonth = true }
                    )
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                DayPager(selectedDay: store.selectedDay) { day in
                    store.selectedDay = day
                }
            }
            // Grouped-фон, а не обычный: белые карточки на нём читаются как
            // карточки. На systemBackground они сливались с фоном.
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            // Reduce Motion: свёртывание календаря — движение, и должно
            // выключаться по системной настройке.
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: preferences.calendarCollapsed)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSearch) {
                SearchSheet { target in
                    showSearch = false
                    Task { await store.addTarget(target) }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet()
            }
            .sheet(isPresented: $showChanges) {
                ChangesSheet(changes: store.pendingChanges) {
                    store.dismissChanges()
                    showChanges = false
                }
            }
            .sheet(isPresented: $showMonth) {
                MonthCalendarSheet(
                    selectedDay: store.selectedDay,
                    dayTypes: store.dayTypes,
                    overrides: store.overrides
                ) { day in
                    store.selectedDay = day
                }
            }
            .navigationDestination(for: Lesson.self) { lesson in
                LessonDetailView(lesson: lesson)
            }
        }
    }

    // MARK: - Шапка

    /// Стеклянная шапка. Навигационная панель скрыта намеренно: только так
    /// стекло кнопок читается как стекло, а не как стекло поверх стекла.
    private var header: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                scheduleSelector

                Spacer(minLength: 0)

                if !store.pendingChanges.isEmpty {
                    glassButton(
                        systemImage: "arrow.triangle.2.circlepath",
                        label: "changes.title",
                        count: store.pendingChanges.count
                    ) {
                        showChanges = true
                    }
                    .glassEffectID("changes-button", in: glassNamespace)
                    .glassEffectTransition(.materialize)
                }

                glassButton(
                    systemImage: "arrow.clockwise",
                    label: "schedule.refresh",
                    rotates: store.isLoading && !reduceMotion
                ) {
                    Task { await store.refresh() }
                }
                .disabled(store.isLoading)
                .glassEffectID("refresh-button", in: glassNamespace)

                glassButton(systemImage: "slider.horizontal.3", label: "settings.title") {
                    showSettings = true
                }
                .glassEffectID("settings-button", in: glassNamespace)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    /// Выбор расписания слева: стеклянная капсула с меню.
    private var scheduleSelector: some View {
        Menu {
            ForEach(store.savedTargets) { target in
                Button {
                    store.select(targetID: target.id)
                } label: {
                    if target.id == store.selectedTargetID {
                        Label(target.displayTitle, systemImage: "checkmark")
                    } else {
                        Text(verbatim: target.displayTitle)
                    }
                }
            }

            Divider()

            Button {
                showSearch = true
            } label: {
                Label("schedule.add", systemImage: "plus")
            }
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: store.selectedTarget?.displayTitle ?? "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .glassEffect(.regular.interactive(), in: .capsule(style: .continuous))
        }
    }

    private func glassButton(
        systemImage: String,
        label: LocalizedStringKey,
        count: Int? = nil,
        rotates: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .symbolEffect(.rotate, isActive: rotates)
                    .symbolEffectsRemoved(reduceMotion)
                    // Декоративный символ: подпись даём через accessibilityLabel,
                    // иначе VoiceOver читает имя SF Symbol.
                    .accessibilityHidden(true)

                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 14, minHeight: 14)
                        .background(Color.accentColor, in: .capsule)
                        .offset(x: 3, y: -3)
                        .accessibilityHidden(true)
                }
            }
            .glassEffect(.regular.interactive(), in: .circle)
        }
        // Явная подпись: по одним иконкам VoiceOver и Voice Control не знают,
        // что делает кнопка.
        .accessibilityLabel(label)
        .buttonStyle(.plain)
    }
}

/// Лента дней с горизонтальным листанием.
///
/// Системный `TabView(.page)` корректно различает горизонтальный свайп ленты
/// и вертикальную прокрутку внутри дня. Держим всего три страницы вокруг
/// выбранного дня: прошлая, текущая и следующая. После свайпа центральная
/// страница пересобирается, поэтому память не растёт с числом дней.
struct DayPager: View {
    let selectedDay: DayKey
    /// Единственная точка записи — стор. Пейджер не меняет день «сам для себя»,
    /// иначе два пейджера (лента и календарь) начинают перебивать друг друга.
    let onSelect: (DayKey) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var anchorDay: DayKey
    @State private var page = 1
    /// Свайп уже записал новый день в стор — не дёргаем анимацию в ответ.
    @State private var isInternalChange = false
    @State private var recenterTask: Task<Void, Never>?

    init(selectedDay: DayKey, onSelect: @escaping (DayKey) -> Void) {
        self.selectedDay = selectedDay
        self.onSelect = onSelect
        _anchorDay = State(initialValue: selectedDay)
    }

    var body: some View {
        TabView(selection: $page) {
            DayPage(day: anchorDay.adding(days: -1)).tag(0)
            DayPage(day: anchorDay).tag(1)
            DayPage(day: anchorDay.adding(days: 1)).tag(2)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .onChange(of: page) { oldPage, newPage in
            guard newPage != 1, !isInternalChange else { return }
            let step = newPage > oldPage ? 1 : -1
            // Сразу сообщаем наружу выбранный день: календарь в шапке
            // синхронизируется с лентой без дополнительных посредников.
            isInternalChange = true
            onSelect(anchorDay.adding(days: step))
            scheduleRecenter(step: step)
        }
        .onChange(of: selectedDay) { oldDay, newDay in
            // Реакция только на внешний выбор (тап по календарю/месяцу).
            guard !isInternalChange, newDay != anchorDay else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                page = newDay > oldDay ? 2 : 0
            }
        }
        .onDisappear { recenterTask?.cancel() }
    }

    private func scheduleRecenter(step: Int) {
        recenterTask?.cancel()
        recenterTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 320))
            guard !Task.isCancelled else { return }

            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                anchorDay = anchorDay.adding(days: step)
                page = 1
                isInternalChange = false
            }
            recenterTask = nil
        }
    }
}

/// Один день: таймлайн с временем слева и карточками справа.
///
/// Время вынесено в отдельную колонку: оно одинаково для всех пар и не должно
/// повторяться внутри каждой карточки. Колонка плюс вертикальная линия дают
/// расписанию читаемый «позвоночник», по которому глаз скользит сверху вниз.
struct DayPage: View {
    let day: DayKey
    @Environment(ScheduleStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    /// Ширина колонки времени и отступ до карточек.
    static let gutterWidth: CGFloat = 52
    static let gutterSpacing: CGFloat = 12
    static var contentInset: CGFloat { gutterWidth + gutterSpacing }

    var body: some View {
        let slots = store.slots(on: day)
        let isToday = day == ScheduleClock.today()

        Group {
            if slots.allSatisfy({ !$0.isActive }) {
                ContentUnavailableView {
                    Label {
                        Text("day.empty.title")
                    } icon: {
                        Image(systemName: "sun.max")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                    }
                } description: {
                    Text("day.empty.description")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        dayHeader(slots: slots)

                        ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                            if index > 0 {
                                let previous = slots[index - 1]
                                let minutes = Bells.breakMinutes(from: previous.end, to: slot.start)
                                if minutes > 0 {
                                    BreakRow(
                                        minutes: minutes,
                                        start: previous.end,
                                        end: slot.start,
                                        isToday: isToday
                                    )
                                }
                            }
                            switch slot {
                            case .active(_, _, _, let lessons):
                                ForEach(lessons) { lesson in
                                    let type = store.overrides.effectiveType(for: lesson)
                                    NavigationLink(value: lesson) {
                                        HStack(alignment: .top, spacing: Self.gutterSpacing) {
                                            TimeGutter(
                                                start: lesson.start,
                                                end: lesson.end,
                                                accent: TypePalette.color(
                                                    for: type,
                                                    overrides: store.overrides,
                                                    scheme: colorScheme
                                                )
                                            )
                                            LessonCard(
                                                lesson: lesson,
                                                type: type,
                                                notePreview: store.text(forLesson: lesson),
                                                isToday: isToday
                                            )
                                        }
                                    }
                                    .buttonStyle(LessonCardButtonStyle())
                                }
                            case .empty(let bell, let start, let end):
                                HStack(alignment: .top, spacing: Self.gutterSpacing) {
                                    TimeGutter(start: start, end: end, accent: .secondary)
                                    EmptySlotCard(
                                        bell: bell,
                                        start: start,
                                        end: end,
                                        isToday: isToday
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
        }
    }

    /// Заголовок дня над таймлайном: без него непонятно, какой день открыт,
    /// если календарь свёрнут или проскроллен.
    private func dayHeader(slots: [DaySlot]) -> some View {
        let lessonCount = slots.reduce(0) { $0 + $1.lessons.count }
        let title: String = {
            guard let date = day.date() else { return day.description }
            let weekday = date.formatted(.dateTime.weekday(.wide))
            let dayMonth = date.formatted(.dateTime.day().month(.wide))
            if day == ScheduleClock.today() {
                return "\(String(localized: "common.today")), \(weekday), \(dayMonth)"
            }
            return "\(weekday), \(dayMonth)"
        }()

        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Text(verbatim: String(
                format: String(localized: "a11y.lessons.count"),
                lessonCount
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.leading, Self.contentInset)
        .padding(.bottom, 4)
    }
}

/// Колонка времени слева от карточки.
struct TimeGutter: View {
    let start: TimeOfDay
    let end: TimeOfDay
    let accent: Color

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: start.description)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Text(verbatim: end.description)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        // Отступ справа: без него точка начала пары касалась последней цифры.
        .padding(.trailing, 8)
        .frame(width: DayPage.gutterWidth, alignment: .trailing)
        .padding(.top, 11)
        .overlay(alignment: .topTrailing) {
            // Точка на «позвоночнике»: отмечает начало пары и красится в цвет
            // её типа, поэтому день читается даже без текста.
            Circle()
                .fill(accent)
                .frame(width: 7, height: 7)
                .offset(x: DayPage.gutterSpacing / 2 + 5, y: 13)
        }
        .accessibilityHidden(true)
    }
}

/// Нажатие на карточку: мягкое уменьшение вместо подсветки текста.
struct LessonCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// Разделитель перемены с закраской прошедшей части.
struct BreakRow: View {
    let minutes: Int
    let start: TimeOfDay
    let end: TimeOfDay
    let isToday: Bool
    @Environment(Preferences.self) private var preferences

    private var label: some View {
        Text(verbatim: Labels.breakDuration(minutes))
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .fixedSize()
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let progress = isToday && preferences.showBreakProgress
                ? TimeProgress.fractionNow(start: start, end: end, date: context.date)
                : nil

            HStack(spacing: 8) {
                hairline
                ZStack {
                    label
                    if let progress {
                        // Закрашиваем сам текст слева направо: тонкая линия
                        // рядом с подписью не показывала, сколько прошло.
                        label
                            .foregroundStyle(Color.accentColor)
                            .mask(alignment: .leading) {
                                GeometryReader { geometry in
                                    Rectangle()
                                        .frame(width: geometry.size.width * progress)
                                }
                            }
                    }
                }
                hairline
            }
            // Перемена выровнена по карточкам, а не по всей ширине: так
            // таймлайн слева остаётся непрерывным.
            .padding(.leading, DayPage.contentInset)
            .padding(.vertical, 6)
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(.quaternary)
            .frame(height: 1)
    }
}

/// Карточка «нет пары».
struct EmptySlotCard: View {
    let bell: Int
    let start: TimeOfDay
    let end: TimeOfDay
    let isToday: Bool
    @Environment(Preferences.self) private var preferences

    var body: some View {
        HStack {
            Text(verbatim: Labels.bell(bell))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("lesson.empty")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(uiColor: .tertiarySystemFill).opacity(0.45), in: .rect(cornerRadius: 16))
        .overlay(alignment: .bottom) {
            if isToday, preferences.showEmptyLessonProgress {
                LessonProgressBar(start: start, end: end)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 3)
            }
        }
    }
}