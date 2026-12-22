import Foundation

// Flexible DTOs for ASURSO / NetSchool (/webapi/*)

struct ASURSODiaryInitResponse: Decodable {
    let students: [ASURSOStudentDTO]?
    let currentStudentId: Int?
    let weekStart: String?
    let weekEnd: String?
    let yaClass: Bool?
}

struct ASURSOStudentDTO: Decodable {
    let studentId: Int
    let nickName: String?
    let fullName: String?
    let className: String?
    let classId: Int?
}

struct ASURSOOrganizationDTO: Decodable {
    let id: Int?
    let name: String?
}

struct ASURSOContextResponse: Decodable {
    let schoolYearId: Int?
    let schoolId: Int?
    let userId: Int?
    let currentDate: String?
    let organization: ASURSOOrganizationDTO?
    let schoolyear: ASURSOYearResponse?
}

struct ASURSODashboardResponse: Decodable {
    let classId: Int?
    let className: String?
    let termId: Int?
    let termName: String?
    let termStartDate: String?
    let termEndDate: String?
}

struct ASURSOYearResponse: Decodable {
    let id: Int
    let schoolId: Int?
    let name: String?
    let startDate: String?
    let endDate: String?
}

struct ASURSOAssignmentTypeDTO: Decodable {
    let id: Int
    let abbr: String?
    let name: String?
    let order: Int?
}

struct ASURSODiaryResponse: Decodable {
    let weekStart: String?
    let weekEnd: String?
    let weekDays: [ASURSOWeekDayDTO]?
    let termName: String?
    let className: String?
}

struct ASURSOWeekDayDTO: Decodable {
    let date: String?
    let lessons: [ASURSOLessonDTO]?
}

struct ASURSOLessonDTO: Decodable {
    let classmeetingId: Int?
    let day: String?
    let relay: Int?
    let room: String?
    let startTime: String?
    let endTime: String?
    let number: Int?
    let subjectName: String?
    let assignments: [ASURSOAssignmentDTO]?
}

struct ASURSOAssignmentDTO: Decodable {
    let id: Int?
    let typeId: Int?
    let assignmentName: String?
    let weight: Double?
    let dueDate: String?
    let classMeetingId: Int?
    let mark: ASURSOMarkDTO?
    let markComment: ASURSOMarkCommentDTO?
    let isDeleted: Bool?

    enum CodingKeys: String, CodingKey {
        case id, typeId, assignmentName, weight, dueDate, classMeetingId, mark, markComment, isDeleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decode(Int.self, forKey: .id)
        typeId = try? c.decode(Int.self, forKey: .typeId)
        assignmentName = try? c.decode(String.self, forKey: .assignmentName)
        if let d = try? c.decode(Double.self, forKey: .weight) {
            weight = d
        } else if let i = try? c.decode(Int.self, forKey: .weight) {
            weight = Double(i)
        } else {
            weight = nil
        }
        dueDate = try? c.decode(String.self, forKey: .dueDate)
        classMeetingId = try? c.decode(Int.self, forKey: .classMeetingId)
        mark = try? c.decode(ASURSOMarkDTO.self, forKey: .mark)
        markComment = try? c.decode(ASURSOMarkCommentDTO.self, forKey: .markComment)
        isDeleted = try? c.decode(Bool.self, forKey: .isDeleted)
    }
}

struct ASURSOMarkDTO: Decodable {
    let assignmentId: Int?
    let studentId: Int?
    let mark: Int?
    let resultScore: Double?
    let dutyMark: Bool?
    let modifyDate: String?

    enum CodingKeys: String, CodingKey {
        case assignmentId, studentId, mark, resultScore, dutyMark, modifyDate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        assignmentId = try? c.decode(Int.self, forKey: .assignmentId)
        studentId = try? c.decode(Int.self, forKey: .studentId)
        if let i = try? c.decode(Int.self, forKey: .mark) {
            mark = i
        } else if let s = try? c.decode(String.self, forKey: .mark), let parsed = Int(s) {
            mark = parsed
        } else {
            mark = nil
        }
        resultScore = try? c.decode(Double.self, forKey: .resultScore)
        dutyMark = try? c.decode(Bool.self, forKey: .dutyMark)
        modifyDate = try? c.decode(String.self, forKey: .modifyDate)
    }
}

struct ASURSOMarkCommentDTO: Decodable {
    let name: String?
}

struct ASURSOAssignDetailResponse: Decodable {
    let id: Int?
    let assignmentName: String?
    let description: String?
    let date: String?
    let weight: Double?
    let subjectGroup: ASURSOSubjectGroupDTO?
    let teachers: [ASURSOTeacherDTO]?
    let attachments: [ASURSOAttachmentDTO]?
}

struct ASURSOSubjectGroupDTO: Decodable {
    let id: Int?
    let name: String?
}

struct ASURSOTeacherDTO: Decodable {
    let id: Int?
    let name: String?
}

struct ASURSOAttachmentDTO: Decodable {
    let id: Int?
    let name: String?
    let originalFileName: String?
    let description: String?
}

struct ASURSOSessionCredentials: Codable {
    let atToken: String
    let cookieHeader: String
    let baseURL: String
    let capturedAt: Date
    var capturedDiaryURL: String? = nil
    var capturedDiaryJSON: String? = nil
}
