import Foundation

enum ASURSOError: LocalizedError {
    case notAuthenticated
    case sessionExpired
    case invalidURL
    case httpError(Int, String)
    case decodingError(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Нужно войти в АСУ РСО через Госуслуги."
        case .sessionExpired:
            return "Сессия АСУ РСО устарела. Войдите снова через Госуслуги."
        case .invalidURL:
            return "Некорректный адрес сервера АСУ РСО."
        case .httpError(let code, let detail):
            return "Ошибка сервера АСУ РСО (HTTP \(code)): \(detail)"
        case .decodingError(let msg):
            return "Не удалось разобрать ответ АСУ РСО: \(msg)"
        }
    }
}

struct ASURSOBootstrapInfo {
    let studentId: Int
    let studentName: String
    let className: String
    let yearId: Int
    let assignmentTypes: [Int: String]
}

struct ASURSOSyncResult {
    let studentName: String
    let className: String
    let termName: String?
    let days: [ScheduleDay]
    let grades: [GradeItem]
    let homework: [HomeworkItem]
    let detectedBells: [BellSlot]
    let diagnostics: [String]
}

final class ASURSOClient {
    static let shared = ASURSOClient()

    private let session: URLSession
    private let samaraCalendar: Calendar
    private let apiDateFormatter: DateFormatter
    private let isoDateTimeFormatter: DateFormatter

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 45
        config.httpShouldSetCookies = false
        self.session = URLSession(configuration: config)

        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        cal.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current
        self.samaraCalendar = cal

        let df = DateFormatter()
        df.calendar = cal
        df.timeZone = cal.timeZone
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        self.apiDateFormatter = df

        let iso = DateFormatter()
        iso.calendar = cal
        iso.timeZone = cal.timeZone
        iso.locale = Locale(identifier: "en_US_POSIX")
        iso.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        self.isoDateTimeFormatter = iso
    }

    // MARK: - Authenticated Request Helper

    private func makeRequest(
        path: String,
        queryItems: [URLQueryItem] = [],
        credentials: ASURSOSessionCredentials
    ) throws -> URLRequest {
        let base = credentials.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: "\(base)/webapi/\(path)") else {
            throw ASURSOError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw ASURSOError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(credentials.atToken, forHTTPHeaderField: "at")
        request.setValue(credentials.cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue(base + "/", forHTTPHeaderField: "Referer")
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 16_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        return request
    }

    private func perform<T: Decodable>(
        _ type: T.Type,
        path: String,
        queryItems: [URLQueryItem] = [],
        credentials: ASURSOSessionCredentials
    ) async throws -> T {
        let request = try makeRequest(path: path, queryItems: queryItems, credentials: credentials)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ASURSOError.httpError(0, "Нет HTTP-ответа")
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            throw ASURSOError.sessionExpired
        }
        guard (200...299).contains(http.statusCode) else {
            let preview = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw ASURSOError.httpError(http.statusCode, preview)
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let preview = String(data: data.prefix(240), encoding: .utf8) ?? ""
            throw ASURSOError.decodingError("\(error.localizedDescription) | \(preview)")
        }
    }

    // MARK: - Bootstrap (studentId, yearId, assignmentTypes)

    func fetchBootstrap(credentials: ASURSOSessionCredentials) async throws -> ASURSOBootstrapInfo {
        let initResp = try await perform(
            ASURSODiaryInitResponse.self,
            path: "student/diary/init",
            credentials: credentials
        )

        let students = initResp.students ?? []
        let selectedStudent: ASURSOStudentDTO?
        if let cur = initResp.currentStudentId {
            if let byId = students.first(where: { $0.studentId == cur }) {
                selectedStudent = byId
            } else if students.indices.contains(cur) {
                selectedStudent = students[cur]
            } else {
                selectedStudent = students.first
            }
        } else {
            selectedStudent = students.first
        }

        guard let student = selectedStudent else {
            throw ASURSOError.decodingError("В ответе diary/init нет списка учеников")
        }

        let yearResp = try await perform(
            ASURSOYearResponse.self,
            path: "years/current",
            credentials: credentials
        )

        var typeMap: [Int: String] = [:]
        if let types = try? await perform(
            [ASURSOAssignmentTypeDTO].self,
            path: "grade/assignment/types",
            queryItems: [URLQueryItem(name: "all", value: "false")],
            credentials: credentials
        ) {
            for t in types {
                typeMap[t.id] = t.name ?? t.abbr ?? "Работа"
            }
        }

        return ASURSOBootstrapInfo(
            studentId: student.studentId,
            studentName: student.nickName ?? "Ученик",
            className: student.className ?? "",
            yearId: yearResp.id,
            assignmentTypes: typeMap
        )
    }

    // MARK: - Full Term Sync (multiple weeks)

    func syncTerm(
        credentials: ASURSOSessionCredentials,
        weeksBack: Int = 9,
        weeksForward: Int = 1
    ) async throws -> ASURSOSyncResult {
        var logs: [String] = []
        let bootstrap = try await fetchBootstrap(credentials: credentials)
        logs.append("OK init: studentId=\(bootstrap.studentId), yearId=\(bootstrap.yearId), types=\(bootstrap.assignmentTypes.count)")

        let today = Date()
        let currentMonday = mondayOfWeek(containing: today)

        var weekRanges: [(Date, Date)] = []
        for offset in (-weeksBack)...weeksForward {
            if let start = samaraCalendar.date(byAdding: .day, value: offset * 7, to: currentMonday),
               let end = samaraCalendar.date(byAdding: .day, value: 6, to: start) {
                weekRanges.append((start, end))
            }
        }

        var rawResponses: [ASURSODiaryResponse] = []
        for (start, end) in weekRanges {
            let startStr = apiDateFormatter.string(from: start)
            let endStr = apiDateFormatter.string(from: end)
            do {
                let weekResp = try await perform(
                    ASURSODiaryResponse.self,
                    path: "student/diary",
                    queryItems: [
                        URLQueryItem(name: "studentId", value: String(bootstrap.studentId)),
                        URLQueryItem(name: "yearId", value: String(bootstrap.yearId)),
                        URLQueryItem(name: "weekStart", value: startStr),
                        URLQueryItem(name: "weekEnd", value: endStr),
                        URLQueryItem(name: "withLaAssigns", value: "true")
                    ],
                    credentials: credentials
                )
                rawResponses.append(weekResp)
            } catch ASURSOError.sessionExpired {
                throw ASURSOError.sessionExpired
            } catch {
                logs.append("WARN week \(startStr): \(error.localizedDescription)")
            }
        }

        // Determine whether weights use x10 NetSchool scaling (10, 20, 30...)
        var allRawWeights: [Double] = []
        for resp in rawResponses {
            for day in resp.weekDays ?? [] {
                for lesson in day.lessons ?? [] {
                    for assign in lesson.assignments ?? [] {
                        if let w = assign.weight, w > 0 {
                            allRawWeights.append(w)
                        }
                    }
                }
            }
        }
        let scaleByTen = GradeCalculator.usesTenScale(rawWeights: allRawWeights)
        logs.append("Loaded \(rawResponses.count) weeks, weightScaleByTen=\(scaleByTen)")

        var daysByKey: [String: ScheduleDay] = [:]
        var gradesById: [String: GradeItem] = [:]
        var homeworkById: [String: HomeworkItem] = [:]
        var bellsByNumber: [Int: (String, String)] = [:]
        var latestTermName: String? = nil

        for resp in rawResponses {
            if let t = resp.termName, !t.isEmpty {
                latestTermName = t
            }
            for dayDTO in resp.weekDays ?? [] {
                guard let dayDate = parseAPIDate(dayDTO.date) else { continue }
                var lessonItems: [LessonItem] = []

                for lessonDTO in (dayDTO.lessons ?? []).sorted(by: { ($0.number ?? 0) < ($1.number ?? 0) }) {
                    let lessonNum = lessonDTO.number ?? (lessonItems.count + 1)
                    let startStr = cleanTime(lessonDTO.startTime)
                    let endStr = cleanTime(lessonDTO.endTime)
                    let subject = (lessonDTO.subjectName ?? "Предмет").trimmingCharacters(in: .whitespacesAndNewlines)
                    let room = (lessonDTO.room ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

                    if !startStr.isEmpty && !endStr.isEmpty {
                        bellsByNumber[lessonNum] = (startStr, endStr)
                    }

                    var lessonHW: [HomeworkItem] = []
                    var lessonGrades: [GradeItem] = []

                    for assign in lessonDTO.assignments ?? [] {
                        if assign.isDeleted == true { continue }

                        let typeName = assign.typeId.flatMap { bootstrap.assignmentTypes[$0] }
                            ?? Self.fallbackTypeName(for: assign.typeId)
                        let title = (assign.assignmentName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let dueDate = parseAPIDate(assign.dueDate) ?? dayDate
                        let rawWeight = assign.weight ?? (scaleByTen ? 10.0 : 1.0)
                        let normWeight = GradeCalculator.normalizeWeight(rawWeight, scaleByTen: scaleByTen)
                        let baseId = assign.id.map(String.init) ?? "\(ScheduleDay.dayKey(for: dayDate))-\(lessonNum)-\(title.hashValue)"

                        let isHomework = typeName.localizedCaseInsensitiveContains("домашн") || assign.typeId == 3
                        if isHomework && !title.isEmpty {
                            let hw = HomeworkItem(
                                id: "hw-\(baseId)",
                                assignmentId: assign.id,
                                subject: subject,
                                title: title,
                                assignmentType: typeName,
                                dueDate: dueDate,
                                weight: normWeight,
                                hasAttachments: false,
                                isDuty: assign.mark?.dutyMark ?? false
                            )
                            lessonHW.append(hw)
                            homeworkById[hw.id] = hw
                        }

                        if let markVal = assign.mark?.mark, markVal >= 1 && markVal <= 5 {
                            let grade = GradeItem(
                                id: "mark-\(baseId)",
                                assignmentId: assign.id,
                                subject: subject,
                                value: markVal,
                                rawWeight: rawWeight,
                                displayWeight: normWeight,
                                date: dueDate,
                                assignmentType: typeName,
                                assignmentTitle: title.isEmpty ? typeName : title,
                                comment: assign.markComment?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                teacherName: nil,
                                isDuty: assign.mark?.dutyMark ?? false,
                                termName: resp.termName
                            )
                            lessonGrades.append(grade)
                            gradesById[grade.id] = grade
                        }
                    }

                    let lessonId = "\(ScheduleDay.dayKey(for: dayDate))-\(lessonNum)-\(lessonDTO.classmeetingId ?? lessonItems.count)"
                    lessonItems.append(
                        LessonItem(
                            id: lessonId,
                            date: dayDate,
                            number: lessonNum,
                            startTime: startStr,
                            endTime: endStr,
                            subject: subject,
                            room: room,
                            topic: nil,
                            homework: lessonHW,
                            grades: lessonGrades
                        )
                    )
                }

                let dayObj = ScheduleDay(date: dayDate, lessons: lessonItems)
                daysByKey[dayObj.id] = dayObj
            }
        }

        let sortedDays = daysByKey.values.sorted { $0.date < $1.date }
        let sortedGrades = gradesById.values.sorted { $0.date > $1.date }
        let sortedHW = homeworkById.values.sorted { $0.dueDate < $1.dueDate }
        let detectedBells = bellsByNumber.keys.sorted().compactMap { num -> BellSlot? in
            guard let pair = bellsByNumber[num] else { return nil }
            return BellSlot(number: num, startTime: pair.0, endTime: pair.1)
        }

        logs.append("Parsed days=\(sortedDays.count), grades=\(sortedGrades.count), hw=\(sortedHW.count), bells=\(detectedBells.count)")

        return ASURSOSyncResult(
            studentName: bootstrap.studentName,
            className: bootstrap.className,
            termName: latestTermName,
            days: sortedDays,
            grades: sortedGrades,
            homework: sortedHW,
            detectedBells: detectedBells,
            diagnostics: logs
        )
    }

    // MARK: - Assignment Details (on demand when tapping a grade)

    func fetchAssignmentDetail(
        assignmentId: Int,
        studentId: Int,
        credentials: ASURSOSessionCredentials
    ) async throws -> AssignmentDetailInfo {
        let resp = try await perform(
            ASURSOAssignDetailResponse.self,
            path: "student/diary/assigns/\(assignmentId)",
            queryItems: [URLQueryItem(name: "studentId", value: String(studentId))],
            credentials: credentials
        )
        let attachments = (resp.attachments ?? []).compactMap { att -> AssignmentAttachmentInfo? in
            guard let id = att.id else { return nil }
            return AssignmentAttachmentInfo(
                id: id,
                name: att.originalFileName ?? att.name ?? "Файл #\(id)",
                description: att.description
            )
        }
        return AssignmentDetailInfo(
            id: resp.id ?? assignmentId,
            assignmentName: resp.assignmentName ?? "",
            description: resp.description,
            teacherName: resp.teachers?.first?.name,
            subjectName: resp.subjectGroup?.name,
            date: resp.date,
            weight: resp.weight,
            attachments: attachments
        )
    }

    // MARK: - Date / Format Helpers

    private func mondayOfWeek(containing date: Date) -> Date {
        let comps = samaraCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return samaraCalendar.date(from: comps) ?? date
    }

    private func parseAPIDate(_ str: String?) -> Date? {
        guard let str = str, !str.isEmpty else { return nil }
        if let d = isoDateTimeFormatter.date(from: str) { return d }
        let prefix = String(str.prefix(10))
        return apiDateFormatter.date(from: prefix)
    }

    private func cleanTime(_ raw: String?) -> String {
        guard let raw = raw, !raw.isEmpty else { return "" }
        let parts = raw.split(separator: ":")
        if parts.count >= 2 {
            return "\(parts[0]):\(parts[1])"
        }
        return raw
    }

    private static func fallbackTypeName(for typeId: Int?) -> String {
        switch typeId {
        case 1: return "Практическая работа"
        case 2: return "Тестирование"
        case 3: return "Домашнее задание"
        case 4: return "Контрольная работа"
        case 5: return "Самостоятельная работа"
        case 10: return "Ответ на уроке"
        case 16: return "Диктант"
        default: return "Работа на уроке"
        }
    }
}
