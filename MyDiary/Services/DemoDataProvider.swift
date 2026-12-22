import Foundation

enum DemoDataProvider {
    static func buildDemoSnapshot(settings: DiarySettings) -> CachedDiarySnapshot {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current

        let today = cal.startOfDay(for: Date())
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)
        let monday = cal.date(from: comps) ?? today

        func dayOffset(_ offset: Int) -> Date {
            cal.date(byAdding: .day, value: offset, to: monday) ?? today
        }

        let bells = BellSlot.standardPreset

        // Realistic grades across subjects with x1, x1.5, x2, x3 weights
        let grades: [GradeItem] = [
            GradeItem(
                id: "demo-g1", assignmentId: 1001, subject: "Алгебра", value: 5,
                rawWeight: 10, displayWeight: 10, date: dayOffset(0), gradedAt: Date(),
                assignmentType: "Контрольная работа",
                assignmentTitle: "Контрольная работа №3: Квадратные неравенства",
                comment: "Решено всё без ошибок, молодец!",
                teacherName: "Иванова Е.В.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g2", assignmentId: 1002, subject: "Алгебра", value: 4,
                rawWeight: 8, displayWeight: 8, date: dayOffset(-5), gradedAt: nil,
                assignmentType: "Самостоятельная работа",
                assignmentTitle: "Самостоятельная работа по графикам функций",
                comment: "Небольшая ошибка в 4-м номере",
                teacherName: "Иванова Е.В.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g3", assignmentId: 1003, subject: "Алгебра", value: 4,
                rawWeight: 5, displayWeight: 5, date: dayOffset(-10), gradedAt: nil,
                assignmentType: "Домашнее задание",
                assignmentTitle: "№ 412–418 (четные)",
                comment: "",
                teacherName: "Иванова Е.В.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g4", assignmentId: 1004, subject: "Русский язык", value: 4,
                rawWeight: 10, displayWeight: 10, date: dayOffset(-1), gradedAt: nil,
                assignmentType: "Диктант",
                assignmentTitle: "Итоговый диктант с грамматическим заданием",
                comment: "2 пунктуационные ошибки",
                teacherName: "Петрова Н.А.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g5", assignmentId: 1005, subject: "Русский язык", value: 5,
                rawWeight: 5, displayWeight: 5, date: dayOffset(-6), gradedAt: nil,
                assignmentType: "Ответ на уроке",
                assignmentTitle: "Разбор сложноподчинённых предложений",
                comment: "Отличный устный ответ",
                teacherName: "Петрова Н.А.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g6", assignmentId: 1006, subject: "Физика", value: 5,
                rawWeight: 8, displayWeight: 8, date: dayOffset(0), gradedAt: Date(),
                assignmentType: "Лабораторная работа",
                assignmentTitle: "Измерение ускорения свободного падения",
                comment: "Аккуратные расчёты и вывод",
                teacherName: "Смирнов А.П.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g7", assignmentId: 1007, subject: "Физика", value: 3,
                rawWeight: 8, displayWeight: 8, date: dayOffset(-7), gradedAt: nil,
                assignmentType: "Тестирование",
                assignmentTitle: "Законы Ньютона (вариант 2)",
                comment: "Повтори формулу второго закона",
                teacherName: "Смирнов А.П.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g8", assignmentId: 1008, subject: "Информатика", value: 5,
                rawWeight: 8, displayWeight: 8, date: dayOffset(-2), gradedAt: nil,
                assignmentType: "Практическая работа",
                assignmentTitle: "Алгоритмы на Python: циклы и списки",
                comment: "Код чистый и быстрый",
                teacherName: "Козлов Д.С.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g9", assignmentId: 1009, subject: "История", value: 4,
                rawWeight: 6, displayWeight: 6, date: dayOffset(-3), gradedAt: nil,
                assignmentType: "Работа с картой",
                assignmentTitle: "Походы и реформы XIX века",
                comment: "",
                teacherName: "Морозова О.И.", isDuty: false, termName: "2 четверть"
            ),
            GradeItem(
                id: "demo-g10", assignmentId: 1010, subject: "Английский язык", value: 5,
                rawWeight: 5, displayWeight: 5, date: dayOffset(-1), gradedAt: nil,
                assignmentType: "Аудирование",
                assignmentTitle: "Unit 4 Listening Comprehension",
                comment: "100%",
                teacherName: "Соколова М.В.", isDuty: false, termName: "2 четверть"
            )
        ]

        let homework: [HomeworkItem] = [
            HomeworkItem(
                id: "demo-hw1", assignmentId: 2001, subject: "Алгебра",
                title: "§ 14 прочитать, решить № 452, 455, 458 (а, б)",
                assignmentType: "Домашнее задание", dueDate: dayOffset(1),
                weight: 1.0, hasAttachments: false, isDuty: false
            ),
            HomeworkItem(
                id: "demo-hw2", assignmentId: 2002, subject: "Русский язык",
                title: "Упр. 214 письменно, подготовиться к сочинению",
                assignmentType: "Домашнее задание", dueDate: dayOffset(1),
                weight: 1.0, hasAttachments: false, isDuty: false
            ),
            HomeworkItem(
                id: "demo-hw3", assignmentId: 2003, subject: "Физика",
                title: "§ 23–24, задачи № 1–3 после параграфа",
                assignmentType: "Домашнее задание", dueDate: dayOffset(2),
                weight: 1.0, hasAttachments: false, isDuty: false
            ),
            HomeworkItem(
                id: "demo-hw4", assignmentId: 2004, subject: "Информатика",
                title: "Написать программу сортировки списка чисел",
                assignmentType: "Домашнее задание", dueDate: dayOffset(3),
                weight: 2.0, hasAttachments: false, isDuty: false
            ),
            HomeworkItem(
                id: "demo-hw5", assignmentId: 2005, subject: "Английский язык",
                title: "Workbook p. 42 ex. 1–4, выучить слова Module 4b",
                assignmentType: "Домашнее задание", dueDate: dayOffset(2),
                weight: 1.0, hasAttachments: false, isDuty: false
            )
        ]

        let weekPlan: [(Int, [(String, String)])] = [
            (0, [("Алгебра", "204"), ("Русский язык", "312"), ("Физика", "218"), ("История", "305"), ("Английский язык", "114"), ("Физкультура", "Спортзал")]),
            (1, [("Геометрия", "204"), ("Русский язык", "312"), ("Информатика", "108"), ("Биология", "215"), ("Литература", "312")]),
            (2, [("Физика", "218"), ("Алгебра", "204"), ("Английский язык", "114"), ("Обществознание", "305"), ("Химия", "220"), ("География", "301")]),
            (3, [("Информатика", "108"), ("Литература", "312"), ("Геометрия", "204"), ("История", "305"), ("ОБЗР", "102")]),
            (4, [("Алгебра", "204"), ("Физика", "218"), ("Русский язык", "312"), ("Английский язык", "114"), ("Физкультура", "Спортзал")])
        ]

        var days: [ScheduleDay] = []
        for (offset, subjects) in weekPlan {
            let date = dayOffset(offset)
            var lessons: [LessonItem] = []
            for (idx, pair) in subjects.enumerated() {
                let num = idx + 1
                let slot = bells.indices.contains(idx) ? bells[idx] : BellSlot(number: num, startTime: "08:00", endTime: "08:45")
                let matchingHW = homework.filter {
                    $0.subject == pair.0 && cal.isDate($0.dueDate, inSameDayAs: date)
                }
                let matchingGrades = grades.filter {
                    $0.subject == pair.0 && cal.isDate($0.date, inSameDayAs: date)
                }
                lessons.append(
                    LessonItem(
                        id: "demo-\(offset)-\(num)",
                        date: date,
                        number: num,
                        startTime: slot.startTime,
                        endTime: slot.endTime,
                        subject: pair.0,
                        room: pair.1,
                        topic: nil,
                        homework: matchingHW,
                        grades: matchingGrades
                    )
                )
            }
            days.append(ScheduleDay(date: date, lessons: lessons))
        }

        let initialNotification = GradeNotificationRecord(
            grade: grades[0],
            detectedAt: Date().addingTimeInterval(-1800),
            previousAverage: 4.00,
            newAverage: 4.50,
            isRead: false
        )

        var known: [String: Int] = [:]
        for g in grades { known[g.id] = g.value }

        var demoSettings = settings
        demoSettings.useDemoMode = true

        return CachedDiarySnapshot(
            studentId: 0,
            studentName: "Ученик (Демо-режим)",
            className: "9А • Школа №16 Жигулёвск",
            termName: "2 четверть",
            lastUpdated: Date(),
            days: days,
            grades: grades,
            homework: homework,
            bells: bells,
            completedHomeworkIds: [],
            knownGradeValues: known,
            notificationHistory: [initialNotification],
            settings: demoSettings
        )
    }

    static func makeSimulatedNewGrade() -> GradeItem {
        GradeItem(
            id: "sim-\(UUID().uuidString.prefix(8))",
            assignmentId: nil,
            subject: "Физика",
            value: 5,
            rawWeight: 10,
            displayWeight: 10,
            date: Date(),
            gradedAt: Date(),
            assignmentType: "Контрольная работа",
            assignmentTitle: "Контрольная работа: Законы сохранения",
            comment: "Отлично справился со всеми задачами!",
            teacherName: "Смирнов А.П.",
            isDuty: false,
            termName: "2 четверть"
        )
    }
}
