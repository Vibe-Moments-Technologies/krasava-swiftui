import SwiftUI
import UIKit

/// Карточка занятия в ленте дня.
struct LessonCard: View {
    let lesson: Lesson
    /// Тип с учётом пользовательских переопределений — считается в сторе,
    /// чтобы карточка не знала про иерархию приоритетов.
    let type: LessonType
    let notePreview: String
    let isToday: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(ScheduleStore.self) private var store
    @Environment(Preferences.self) private var preferences

    private var accent: Color {
        TypePalette.color(for: type, overrides: store.overrides, scheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            subject
            details
            if !notePreview.isEmpty { note }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // На grouped-фоне страницы карточка обязана отличаться по цвету, иначе
        // в светлой теме белое сливается с белым и границ карточки не видно.
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        .overlay(alignment: .bottom) {
            if isToday, preferences.showLessonProgress {
                LessonProgressBar(start: lesson.start, end: lesson.end)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 5)
                    .accessibilityHidden(true)
            }
        }
        // Полоска прогресса не должна вылезать за скругление карточки.
        .clipShape(.rect(cornerRadius: 16))
        // Одна пара — один доступный элемент. Цвет бейджа не должен быть
        // единственным способом узнать тип: тип озвучивается текстом.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [
            Labels.bell(lesson.bell),
            "\(lesson.start.description) – \(lesson.end.description)",
            lesson.subject,
            type.displayName,
        ]
        if let teacher = lesson.teachers.first { parts.append(teacher) }
        parts.append(lesson.isRemote ? String(localized: "lesson.remote") : lesson.physicalRooms.joined(separator: ", "))
        if !notePreview.isEmpty { parts.append(notePreview) }
        return parts.joined(separator: ", ")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(verbatim: Labels.bell(lesson.bell))
                .font(.caption2.weight(.bold))
                .foregroundStyle(accent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(accent.opacity(0.14), in: .rect(cornerRadius: 7))

            Spacer(minLength: 0)

            Text(verbatim: type.badge)
                .font(.caption2.weight(.bold))
                .foregroundStyle(accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(TypePalette.badgeBackground(for: type, overrides: store.overrides, scheme: colorScheme), in: .capsule)
        }
    }

    private var subject: some View {
        Text(verbatim: preferences.abbreviatedNames ? Self.abbreviate(lesson.subject) : lesson.subject)
            .font(.headline)
            .foregroundStyle(.primary)
            .lineLimit(2)
    }

    @ViewBuilder
    private var details: some View {
        if !lesson.teachers.isEmpty {
            Label {
                Text(verbatim: lesson.teachers.joined(separator: ", "))
            } icon: {
                Image(systemName: "person")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }

        if lesson.isRemote {
            Label {
                Text("lesson.remote")
            } icon: {
                Image(systemName: "video")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
        } else if !lesson.physicalRooms.isEmpty {
            Label {
                Text(verbatim: lesson.physicalRooms.joined(separator: ", "))
            } icon: {
                Image(systemName: "mappin.and.ellipse")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private var note: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "note.text")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(verbatim: notePreview)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
    }

    /// Сокращение названия предмета по первым буквам слов.
    ///
    /// Не обрезка: «Базы данных» → «БД», а не «Базы да…». Названия из двух
    /// слов и короче не трогаем — сокращение сделало бы их непонятнее.
    static func abbreviate(_ subject: String) -> String {
        let words = subject.split(whereSeparator: \.isWhitespace)
        guard words.count > 2 else { return subject }
        return words.compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// Полоска прогресса идущей пары.
///
/// Обновляется по таймеру раз в минуту, но только когда пара действительно
/// идёт: до и после неё полоски нет вовсе.
struct LessonProgressBar: View {
    let start: TimeOfDay
    let end: TimeOfDay

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let progress = TimeProgress.fractionNow(start: start, end: end, date: context.date) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        // Трек бледный, но заметный: на белой карточке
                        // .quaternary полностью исчезал.
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: max(geometry.size.width * progress, 3))
                    }
                }
                .frame(height: 3)
                .padding(.top, 4)
            }
        }
    }
}