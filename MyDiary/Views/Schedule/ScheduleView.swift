import SwiftUI

struct ScheduleView: View {
    @EnvironmentObject var store: DiaryStore
    @State private var weekOffset: Int = 0
    @State private var selectedDayIndex: Int = 0
    @State private var now: Date = Date()

    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current
        return c
    }

    private var weekDates: [Date] {
        let today = calendar.startOfDay(for: Date())
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)
        let thisMonday = calendar.date(from: comps) ?? today
        let targetMonday = calendar.date(byAdding: .day, value: weekOffset * 7, to: thisMonday) ?? thisMonday
        return (0..<6).compactMap { calendar.date(byAdding: .day, value: $0, to: targetMonday) }
    }

    private var selectedDate: Date {
        let dates = weekDates
        guard dates.indices.contains(selectedDayIndex) else { return dates.first ?? Date() }
        return dates[selectedDayIndex]
    }

    private var selectedDay: ScheduleDay? {
        let key = ScheduleDay.dayKey(for: selectedDate)
        return store.snapshot.days.first(where: { $0.id == key })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let error = store.errorMessage {
                        ErrorBanner(message: error) {
                            store.showLoginSheet = true
                        }
                    }

                    if let status = currentBellStatus {
                        LiveBellBanner(status: status)
                    }

                    weekNavigator
                    dayStrip

                    if let day = selectedDay, !day.lessons.isEmpty {
                        LazyVStack(spacing: 10) {
                            ForEach(day.lessons) { lesson in
                                LessonCardView(lesson: lesson)
                            }
                        }
                        .padding(.horizontal, 16)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "sun.max.fill")
                                .font(.system(size: 36))
                                .foregroundColor(.orange.opacity(0.8))
                            Text("Уроков на этот день нет")
                                .font(.headline)
                            Text("Потяните вниз для обновления или выберите другой день.")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .padding(.horizontal, 24)
                    }
                }
                .padding(.vertical, 10)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Дневник")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await store.syncNow() }
                    } label: {
                        if store.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    if weekOffset != 0 {
                        Button("Сегодня") {
                            weekOffset = 0
                            selectTodayIndex()
                        }
                        .font(.subheadline.weight(.medium))
                    }
                }
            }
            .refreshable {
                await store.syncNow()
            }
            .onAppear {
                selectTodayIndex()
                jumpToLatestAvailableWeekIfNeeded()
            }
            .onChange(of: store.snapshot.days.count) { _ in
                jumpToLatestAvailableWeekIfNeeded()
            }
            .onReceive(timer) { tick in
                now = tick
            }
        }
    }

    private var weekNavigator: some View {
        HStack {
            Button {
                weekOffset -= 1
            } label: {
                Image(systemName: "chevron.left.circle.fill")
                    .font(.title3)
                    .foregroundColor(.secondary)
            }

            Spacer()

            VStack(spacing: 2) {
                Text(weekTitle)
                    .font(.subheadline.weight(.semibold))
                if let term = store.snapshot.termName, !term.isEmpty {
                    Text(term)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Button {
                weekOffset += 1
            } label: {
                Image(systemName: "chevron.right.circle.fill")
                    .font(.title3)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 18)
    }

    private var dayStrip: some View {
        let shortNames = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
        return HStack(spacing: 6) {
            ForEach(Array(weekDates.enumerated()), id: \.offset) { idx, date in
                let isSelected = idx == selectedDayIndex
                let isToday = calendar.isDateInToday(date)
                let dayKey = ScheduleDay.dayKey(for: date)
                let hasGrades = store.snapshot.days.first(where: { $0.id == dayKey })?.lessons.contains(where: { !$0.grades.isEmpty }) ?? false

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selectedDayIndex = idx
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(shortNames[idx])
                            .font(.caption2.weight(.medium))
                            .foregroundColor(isSelected ? .white.opacity(0.9) : .secondary)

                        Text("\(calendar.component(.day, from: date))")
                            .font(.callout.weight(.bold))
                            .foregroundColor(isSelected ? .white : (isToday ? Color("AccentColor") : .primary))

                        Circle()
                            .fill(hasGrades ? (isSelected ? Color.white : Color.green) : Color.clear)
                            .frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? Color("AccentColor") : Color(.secondarySystemGroupedBackground))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    private var weekTitle: String {
        guard let first = weekDates.first, let last = weekDates.last else { return "" }
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.timeZone = calendar.timeZone
        df.dateFormat = "d MMM"
        return "\(df.string(from: first)) – \(df.string(from: last))"
    }

    private func selectTodayIndex() {
        let weekday = calendar.component(.weekday, from: Date())
        // Gregorian: 1=Sun, 2=Mon..7=Sat
        if weekday >= 2 && weekday <= 7 {
            selectedDayIndex = weekday - 2
        } else {
            selectedDayIndex = 0
        }
    }

    private func jumpToLatestAvailableWeekIfNeeded() {
        let currentKeys = Set(weekDates.map { ScheduleDay.dayKey(for: $0) })
        let hasLessonsThisWeek = store.snapshot.days.contains { currentKeys.contains($0.id) && !$0.lessons.isEmpty }
        guard !hasLessonsThisWeek,
              let latestDay = store.snapshot.days.last(where: { !$0.lessons.isEmpty }) else {
            return
        }
        let today = calendar.startOfDay(for: Date())
        let todayComps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)
        let thisMonday = calendar.date(from: todayComps) ?? today

        let targetComps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: latestDay.date)
        let targetMonday = calendar.date(from: targetComps) ?? latestDay.date

        let diffDays = calendar.dateComponents([.day], from: thisMonday, to: targetMonday).day ?? 0
        weekOffset = diffDays / 7
        let wd = calendar.component(.weekday, from: latestDay.date)
        selectedDayIndex = (wd >= 2 && wd <= 7) ? (wd - 2) : 0
    }

    private var currentBellStatus: LiveBellInfo? {
        let bells = store.snapshot.bells
        guard !bells.isEmpty else { return nil }
        let comps = calendar.dateComponents([.hour, .minute, .weekday], from: now)
        guard let h = comps.hour, let m = comps.minute, let wd = comps.weekday, wd != 1 else { return nil }
        let curMin = h * 60 + m

        for (index, slot) in bells.enumerated() {
            guard let start = slot.startMinutes, let end = slot.endMinutes else { continue }
            if curMin >= start && curMin < end {
                let remaining = end - curMin
                let progress = Double(curMin - start) / Double(max(1, end - start))
                return LiveBellInfo(
                    title: "Идёт \(slot.number)-й урок (\(slot.startTime)–\(slot.endTime))",
                    subtitle: "До звонка осталось \(remaining) мин",
                    progress: progress,
                    isBreak: false
                )
            }
            if index + 1 < bells.count,
               let nextStart = bells[index + 1].startMinutes,
               curMin >= end && curMin < nextStart {
                let remaining = nextStart - curMin
                let progress = Double(curMin - end) / Double(max(1, nextStart - end))
                return LiveBellInfo(
                    title: "Перемена перед \(bells[index + 1].number)-м уроком",
                    subtitle: "До начала урока \(remaining) мин",
                    progress: progress,
                    isBreak: true
                )
            }
        }
        return nil
    }
}

private struct LiveBellInfo {
    let title: String
    let subtitle: String
    let progress: Double
    let isBreak: Bool
}

private struct LiveBellBanner: View {
    let status: LiveBellInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: status.isBreak ? "cup.and.saucer.fill" : "bell.fill")
                    .foregroundColor(status.isBreak ? .orange : Color("AccentColor"))
                Text(status.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(status.subtitle)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.secondary)
            }
            ProgressView(value: status.progress)
                .tint(status.isBreak ? .orange : Color("AccentColor"))
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
        .padding(.horizontal, 16)
    }
}

private struct LessonCardView: View {
    @EnvironmentObject var store: DiaryStore
    let lesson: LessonItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 2) {
                    Text("\(lesson.number)")
                        .font(.headline.bold())
                        .foregroundColor(Color("AccentColor"))
                    if !lesson.startTime.isEmpty {
                        Text(lesson.startTime)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                        Text(lesson.endTime)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary.opacity(0.75))
                    }
                }
                .frame(width: 42)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(lesson.subject)
                            .font(.headline)
                            .foregroundColor(.primary)
                        Spacer()
                        if !lesson.room.isEmpty {
                            Text("каб. \(lesson.room)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color(.tertiarySystemFill))
                                .cornerRadius(6)
                        }
                    }

                    if !lesson.grades.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(lesson.grades) { grade in
                                    Button {
                                        store.openGrade(grade)
                                    } label: {
                                        GradePillView(grade: grade)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }

                    if !lesson.homework.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(lesson.homework) { hw in
                                let done = store.isHomeworkCompleted(hw)
                                Button {
                                    store.toggleHomeworkCompleted(hw)
                                } label: {
                                    HStack(alignment: .top, spacing: 6) {
                                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                            .font(.subheadline)
                                            .foregroundColor(done ? .green : .secondary)
                                            .padding(.top, 1)
                                        Text(hw.title)
                                            .font(.subheadline)
                                            .strikethrough(done)
                                            .foregroundColor(done ? .secondary : .primary)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }
}

struct GradePillView: View {
    let grade: GradeItem

    var body: some View {
        HStack(spacing: 3) {
            Text("\(grade.value)")
                .font(.subheadline.bold())
            Text(grade.weightLabel)
                .font(.system(size: 10, weight: .semibold))
                .opacity(0.88)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(grade.color)
        .cornerRadius(8)
    }
}

struct ErrorBanner: View {
    let message: String
    let onAction: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text(message)
                .font(.caption)
                .foregroundColor(.primary)
            Spacer()
            Button("Войти") {
                onAction()
            }
            .font(.caption.bold())
        }
        .padding(10)
        .background(Color.orange.opacity(0.14))
        .cornerRadius(12)
        .padding(.horizontal, 16)
    }
}
