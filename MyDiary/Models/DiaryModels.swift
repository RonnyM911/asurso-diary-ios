import Foundation
import SwiftUI

// MARK: - Grade Model

struct GradeItem: Identifiable, Codable, Hashable {
    let id: String              // Stable unique key (assignmentId or synthetic)
    let assignmentId: Int?      // Raw ASURSO assignmentId for fetching details
    let subject: String
    let value: Int              // 2, 3, 4, 5
    let rawWeight: Double       // Raw weight from ASURSO (e.g. 8, 10, 20 or 1, 2, 3)
    let displayWeight: Double   // Normalized multiplier or raw weight
    let date: Date              // Lesson / due date
    let gradedAt: Date?         // Exact timestamp teacher set the grade (mark.modifyDate)
    let assignmentType: String  // "Контрольная работа", "Ответ на уроке", etc.
    let assignmentTitle: String // Description/topic of the graded work
    let comment: String         // Teacher's markComment if any
    let teacherName: String?    // Loaded on demand from assignDetails
    let isDuty: Bool            // "Точка" / долг (dutyMark)
    let termName: String?

    var weightLabel: String {
        if rawWeight > 5 {
            if rawWeight.truncatingRemainder(dividingBy: 1) == 0 {
                return "в.\(Int(rawWeight))"
            } else {
                return String(format: "в.%.1f", rawWeight)
            }
        }
        if displayWeight.truncatingRemainder(dividingBy: 1) == 0 {
            return "×\(Int(displayWeight))"
        } else {
            return String(format: "×%.1f", displayWeight)
        }
    }

    var effectiveWeight: Double {
        if rawWeight > 0 { return rawWeight }
        return max(displayWeight, 0.1)
    }

    var color: Color {
        switch value {
        case 5: return Color(red: 0.08, green: 0.68, blue: 0.42)
        case 4: return Color(red: 0.22, green: 0.52, blue: 0.96)
        case 3: return Color(red: 0.94, green: 0.58, blue: 0.12)
        default: return Color(red: 0.90, green: 0.24, blue: 0.26)
        }
    }
}

// MARK: - Homework Model

struct HomeworkItem: Identifiable, Codable, Hashable {
    let id: String
    let assignmentId: Int?
    let subject: String
    let title: String
    let assignmentType: String
    let dueDate: Date
    let weight: Double?
    let hasAttachments: Bool
    let isDuty: Bool
}

// MARK: - Lesson & Schedule Day

struct LessonItem: Identifiable, Codable, Hashable {
    let id: String
    let date: Date
    let number: Int
    let startTime: String       // "08:30"
    let endTime: String         // "09:15"
    let subject: String
    let room: String
    let topic: String?
    let homework: [HomeworkItem]
    let grades: [GradeItem]
}

struct ScheduleDay: Identifiable, Codable, Hashable {
    var id: String { Self.dayKey(for: date) }
    let date: Date
    let lessons: [LessonItem]

    static func dayKey(for date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Europe/Samara") ?? .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

// MARK: - Subject Summary

struct SubjectSummary: Identifiable, Hashable {
    var id: String { subject }
    let subject: String
    let grades: [GradeItem]
    let weightedAverage: Double
    let arithmeticAverage: Double
    let totalWeight: Double

    func roundedGrade(threshold: Double) -> Int {
        let floorVal = floor(weightedAverage)
        let frac = weightedAverage - floorVal
        if frac >= (threshold - floor(threshold)) {
            return min(5, max(2, Int(floorVal) + 1))
        }
        return min(5, max(2, Int(floorVal)))
    }
}

// MARK: - Bell Schedule

struct BellSlot: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var number: Int
    var startTime: String   // "08:00"
    var endTime: String     // "08:45"

    var startMinutes: Int? { Self.parseMinutes(startTime) }
    var endMinutes: Int? { Self.parseMinutes(endTime) }

    static func parseMinutes(_ hhmm: String) -> Int? {
        let parts = hhmm.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }

    static let standardPreset: [BellSlot] = [
        BellSlot(number: 1, startTime: "08:00", endTime: "08:45"),
        BellSlot(number: 2, startTime: "08:55", endTime: "09:40"),
        BellSlot(number: 3, startTime: "10:00", endTime: "10:45"),
        BellSlot(number: 4, startTime: "11:05", endTime: "11:50"),
        BellSlot(number: 5, startTime: "12:00", endTime: "12:45"),
        BellSlot(number: 6, startTime: "12:55", endTime: "13:40"),
        BellSlot(number: 7, startTime: "13:50", endTime: "14:35"),
        BellSlot(number: 8, startTime: "14:45", endTime: "15:30")
    ]

    static let shortenedPreset: [BellSlot] = [
        BellSlot(number: 1, startTime: "08:00", endTime: "08:30"),
        BellSlot(number: 2, startTime: "08:40", endTime: "09:10"),
        BellSlot(number: 3, startTime: "09:25", endTime: "09:55"),
        BellSlot(number: 4, startTime: "10:10", endTime: "10:40"),
        BellSlot(number: 5, startTime: "10:50", endTime: "11:20"),
        BellSlot(number: 6, startTime: "11:30", endTime: "12:00"),
        BellSlot(number: 7, startTime: "12:10", endTime: "12:40")
    ]
}

// MARK: - New Grade Notification Record

struct GradeNotificationRecord: Identifiable, Codable, Hashable {
    var id: String { grade.id }
    let grade: GradeItem
    let detectedAt: Date
    let previousAverage: Double?
    let newAverage: Double
    var isRead: Bool
}

// MARK: - User Preferences

struct DiarySettings: Codable {
    var roundingThreshold: Double = 4.60        // 4.50, 4.60, 4.65
    var termWeeksToLoad: Int = 9                // Weeks back to build full term grades
    var notificationsEnabled: Bool = true
    var bellRemindersEnabled: Bool = false
    var useDemoMode: Bool = false
    var customBaseURL: String = "https://asurso.ru"
    var studentDisplayName: String = ""
    var schoolDisplayName: String = "ГБОУ СОШ № 16 г. Жигулёвск"
}

// MARK: - Assignment Detailed Info (from /webapi/student/diary/assigns/{id})

struct AssignmentDetailInfo: Codable, Hashable {
    let id: Int
    let assignmentName: String
    let description: String?
    let teacherName: String?
    let subjectName: String?
    let date: String?
    let weight: Double?
    let attachments: [AssignmentAttachmentInfo]
}

struct AssignmentAttachmentInfo: Identifiable, Codable, Hashable {
    let id: Int
    let name: String
    let description: String?
}
