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
    let yearName: String?
    let yearStart: Date?
    let yearEnd: Date?
    let initWeekStart: Date?
    let serverDate: Date?
    let assignmentTypes: [Int: String]
    let bootstrapLogs: [String]
}

struct ASURSOSyncResult {
    let studentId: Int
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
    private let ruDateFormatter: DateFormatter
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

        let ru = DateFormatter()
        ru.calendar = cal
        ru.timeZone = cal.timeZone
        ru.locale = Locale(identifier: "en_US_POSIX")
        ru.dateFormat = "dd.MM.yyyy"
        self.ruDateFormatter = ru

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

    private func performRaw(
        path: String,
        queryItems: [URLQueryItem] = [],
        credentials: ASURSOSessionCredentials
    ) async throws -> (Data, HTTPURLResponse) {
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
        return (data, http)
    }

    private func perform<T: Decodable>(
        _ type: T.Type,
        path: String,
        queryItems: [URLQueryItem] = [],
        credentials: ASURSOSessionCredentials
    ) async throws -> T {
        let (data, _) = try await performRaw(path: path, queryItems: queryItems, credentials: credentials)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let preview = String(data: data.prefix(240), encoding: .utf8) ?? ""
            throw ASURSOError.decodingError("\(error.localizedDescription) | \(preview)")
        }
    }

    // MARK: - Bootstrap (studentId, yearId, assignmentTypes, server dates)

    func fetchBootstrap(credentials: ASURSOSessionCredentials) async throws -> ASURSOBootstrapInfo {
        var logs: [String] = []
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

        let contextResp = try? await perform(
            ASURSOContextResponse.self,
            path: "context",
            credentials: credentials
        )

        let yearResp = try? await perform(
            ASURSOYearResponse.self,
            path: "years/current",
            credentials: credentials
        )

        let resolvedYearId = contextResp?.schoolYearId ?? yearResp?.id ?? 0
        logs.append("init: studentId=\(student.studentId), cur=\(initResp.currentStudentId ?? -1), totalStudents=\(students.count)")
        logs.append("init.weekStart=\(initResp.weekStart ?? "nil"), ctxDate=\(contextResp?.currentDate ?? "nil")")
        logs.append("year: ctxId=\(contextResp?.schoolYearId ?? -1), curId=\(yearResp?.id ?? -1), name=\(yearResp?.name ?? "nil"), range=\(yearResp?.startDate ?? "nil")..\(yearResp?.endDate ?? "nil")")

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
            studentName: student.fullName ?? student.nickName ?? "Ученик",
            className: student.className ?? "",
            yearId: resolvedYearId,
            yearName: yearResp?.name,
            yearStart: parseAPIDate(yearResp?.startDate),
            yearEnd: parseAPIDate(yearResp?.endDate),
            initWeekStart: parseAPIDate(initResp.weekStart),
            serverDate: parseAPIDate(contextResp?.currentDate),
            assignmentTypes: typeMap,
            bootstrapLogs: logs
        )
    }

    // MARK: - Full Term Sync (multiple weeks)

    func syncTerm(
        credentials: ASURSOSessionCredentials,
        weeksBack: Int = 9,
        weeksForward: Int = 1
    ) async throws -> ASURSOSyncResult {
        let bootstrap = try await fetchBootstrap(credentials: credentials)
        var logs = bootstrap.bootstrapLogs
        logs.append("types=\(bootstrap.assignmentTypes.count)")

        // If we captured the exact working /webapi/student/diary URL from ASURSO's own WebView,
        // preserve ALL its query parameters (studentId, yearId, vers, ringTime, schoolId, etc.)!
        var baseQueryItems: [URLQueryItem] = []
        var capturedAnchorDate: Date? = nil
        var capturedSpanDays: Int = 6
        var capturedWeekStartUsesISO = false
        var diaryEndpointPath = "student/diary"

        if let rawURLStr = credentials.capturedDiaryURL,
           let comps = URLComponents(string: rawURLStr) {
            if let range = comps.path.range(of: "/webapi/", options: .caseInsensitive) {
                diaryEndpointPath = String(comps.path[range.upperBound...])
            }
            let items = comps.queryItems ?? []
            baseQueryItems = items.filter {
                let low = $0.name.lowercased()
                return low != "weekstart" && low != "weekend"
            }
            if let ws = items.first(where: { $0.name.lowercased() == "weekstart" })?.value {
                capturedWeekStartUsesISO = ws.contains("T")
                capturedAnchorDate = parseAPIDate(ws)
            }
            if let ws = capturedAnchorDate,
               let weStr = items.first(where: { $0.name.lowercased() == "weekend" })?.value,
               let we = parseAPIDate(weStr) {
                let diff = samaraCalendar.dateComponents([.day], from: ws, to: we).day ?? 6
                if diff >= 4 && diff <= 7 {
                    capturedSpanDays = diff
                }
            }
            logs.append("capturedURL: path=\(diaryEndpointPath), query=\(comps.query ?? "")")
        } else {
            baseQueryItems = [
                URLQueryItem(name: "studentId", value: String(bootstrap.studentId)),
                URLQueryItem(name: "yearId", value: String(bootstrap.yearId)),
                URLQueryItem(name: "withLaAssigns", value: "false")
            ]
        }

        // Pick the smartest anchor date:
        // 1. Exact weekStart from captured working ASURSO request
        // 2. ASURSO's own init.weekStart
        // 3. serverDate from /webapi/context or device Date() clamped to school year
        var anchorDate = capturedAnchorDate ?? bootstrap.initWeekStart ?? bootstrap.serverDate ?? Date()
        if let yStart = bootstrap.yearStart, let yEnd = bootstrap.yearEnd {
            if anchorDate < yStart {
                anchorDate = yStart
            } else if anchorDate > yEnd {
                anchorDate = yEnd
            }
        }

        let anchorMonday = mondayOfWeek(containing: anchorDate)
        logs.append("anchorMonday=\(apiDateFormatter.string(from: anchorMonday)) (span=\(capturedSpanDays)d)")

        func formatWeekParam(_ d: Date) -> String {
            let ymd = apiDateFormatter.string(from: d)
            return capturedWeekStartUsesISO ? "\(ymd)T00:00:00" : ymd
        }

        var rawResponses: [ASURSODiaryResponse] = []

        // Always include the captured diary JSON directly if present so current week is 100% guaranteed
        if let capturedJSON = credentials.capturedDiaryJSON,
           let data = capturedJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(ASURSODiaryResponse.self, from: data),
           (decoded.weekDays?.count ?? 0) > 0 {
            rawResponses.append(decoded)
            logs.append("imported captured JSON directly: days=\(decoded.weekDays?.count ?? 0)")
        }

        var weekRanges: [(Date, Date)] = []
        for offset in (-weeksBack)...weeksForward {
            if let start = samaraCalendar.date(byAdding: .day, value: offset * 7, to: anchorMonday),
               let end = samaraCalendar.date(byAdding: .day, value: capturedSpanDays, to: start) {
                weekRanges.append((start, end))
            }
        }

        // Fetch all weeks concurrently using the EXACT captured path & query parameters
        await withTaskGroup(of: (String, Result<ASURSODiaryResponse, Error>).self) { group in
            for (start, end) in weekRanges {
                let startStr = formatWeekParam(start)
                let endStr = formatWeekParam(end)
                var q = baseQueryItems
                q.append(URLQueryItem(name: "weekStart", value: startStr))
                q.append(URLQueryItem(name: "weekEnd", value: endStr))
                group.addTask {
                    do {
                        let resp = try await self.perform(
                            ASURSODiaryResponse.self,
                            path: diaryEndpointPath,
                            queryItems: q,
                            credentials: credentials
                        )
                        return (startStr, .success(resp))
                    } catch {
                        return (startStr, .failure(error))
                    }
                }
            }

            for await (weekStr, result) in group {
                switch result {
                case .success(let resp):
                    rawResponses.append(resp)
                case .failure(let err):
                    logs.append("WARN \(weekStr): \(err.localizedDescription)")
                }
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

        logs.append("Parsed days=\(sortedDays.count), grades=\(sortedGrades.count), hw=\(sortedHW.count), bells=\(detectedBells.count), scale10=\(scaleByTen)")

        return ASURSOSyncResult(
            studentId: bootstrap.studentId,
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
        if let d = apiDateFormatter.date(from: prefix) { return d }
        if let d = ruDateFormatter.date(from: prefix) { return d }
        return nil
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
